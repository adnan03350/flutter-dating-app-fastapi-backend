"""Media storage with signed, expiring URLs. Backends: local disk (dev) and S3-compatible (prod).

Keys are always `u/<user_id>/<uuid>.<ext>`; verification selfies live under `u/<id>/verification/`
and are never signed for ordinary users - only through the staff review endpoint."""
import hashlib
import hmac
import os
import time
import uuid
from pathlib import Path
from urllib.parse import quote

from fastapi import HTTPException

from ..config import get_settings

SIGNATURES = [
    (b"\xff\xd8\xff", "jpg", "image/jpeg"),
    (b"\x89PNG\r\n\x1a\n", "png", "image/png"),
    (b"GIF8", "gif", "image/gif"),
]


def sniff(data: bytes) -> tuple[str, str] | None:
    for magic, ext, mime in SIGNATURES:
        if data.startswith(magic):
            return ext, mime
    if data[:4] == b"RIFF" and data[8:12] == b"WEBP":
        return "webp", "image/webp"
    if data[4:8] == b"ftyp":
        brand = data[8:12]
        if brand in (b"M4A ", b"M4B "):
            return "m4a", "audio/mp4"
        return "mp4", "video/mp4"
    return None


def kind_of(mime: str) -> str:
    return "photo" if mime.startswith("image/") else "video" if mime.startswith("video/") else "voice"


def new_key(user_id: int, ext: str, private: bool = False) -> str:
    return f"u/{user_id}/{'verification/' if private else ''}{uuid.uuid4().hex}.{ext}"


def _sig(key: str, exp: int) -> str:
    return hmac.new(get_settings().media_secret.encode(), f"{key}:{exp}".encode(), hashlib.sha256).hexdigest()


def is_private(key: str) -> bool:
    return "/verification/" in key


def sign(key: str, ttl: int = 900, *, staff: bool = False) -> str | None:
    if is_private(key) and not staff:
        return None
    s = get_settings()
    if s.storage_backend == "s3":
        return _s3().generate_presigned_url("get_object", Params={"Bucket": s.s3_bucket, "Key": key}, ExpiresIn=ttl)
    exp = int(time.time()) + ttl
    return f"/media/file?key={quote(key)}&exp={exp}&sig={_sig(key, exp)}"


def verify_signed(key: str, exp: int, sig: str) -> bool:
    return exp >= time.time() and hmac.compare_digest(sig, _sig(key, exp))


def _path(key: str) -> Path:
    root = Path(get_settings().media_dir).resolve()
    p = (root / key).resolve()
    if root not in p.parents:  # path traversal guard
        raise HTTPException(400, "Bad key")
    return p


def save_local(key: str, data: bytes) -> None:
    p = _path(key)
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_bytes(data)


def read_local(key: str) -> bytes:
    p = _path(key)
    if not p.exists():
        raise HTTPException(404, "Not found")
    return p.read_bytes()


def delete(key: str) -> None:
    s = get_settings()
    if s.storage_backend == "s3":
        _s3().delete_object(Bucket=s.s3_bucket, Key=key)
    else:
        try:
            os.remove(_path(key))
        except FileNotFoundError:
            pass


def _s3():  # pragma: no cover - requires credentials
    import boto3

    s = get_settings()
    if not (s.s3_bucket and s.s3_access_key and s.s3_secret_key):
        raise HTTPException(503, "S3 storage is not configured")
    return boto3.client("s3", endpoint_url=s.s3_endpoint or None, aws_access_key_id=s.s3_access_key,
                        aws_secret_access_key=s.s3_secret_key, region_name=s.s3_region)


def presign_put(key: str, content_type: str, ttl: int = 600) -> str:  # pragma: no cover
    return _s3().generate_presigned_url("put_object", Params={
        "Bucket": get_settings().s3_bucket, "Key": key, "ContentType": content_type}, ExpiresIn=ttl)
