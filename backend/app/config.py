from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_env: str = "development"
    database_url: str = "sqlite+aiosqlite:///./veo_dev.db"
    jwt_secret: str = "dev-only-secret-change-me-0123456789abcdef"
    jwt_ttl_minutes: int = 60 * 24 * 7
    auth_mode: str = "local"  # local | firebase
    firebase_project_id: str = ""
    location_hmac_secret: str = "dev-only-location-secret"
    redis_url: str = ""
    llm_provider: str = "none"
    anthropic_api_key: str = ""
    min_age: int = 18

    # Media storage: local (dev) or s3 (any S3-compatible: AWS, R2, B2, MinIO)
    storage_backend: str = "local"
    media_dir: str = "./media"
    media_secret: str = "dev-only-media-secret"
    media_max_bytes: int = 15 * 1024 * 1024
    s3_bucket: str = ""
    s3_endpoint: str = ""
    s3_access_key: str = ""
    s3_secret_key: str = ""
    s3_region: str = "auto"

    cors_origins: str = ""  # comma separated; admin dashboard origin(s)
    sentry_dsn: str = ""
    trust_proxy: bool = False

    # Nearby privacy
    nearby_cell_deg: float = 0.02  # ~2.2 km grid; precise coords are never stored
    nearby_min_anonymity: int = 3  # hide results unless >= k users share the area
    nearby_max_results: int = 50

    @property
    def is_production(self) -> bool:
        return self.app_env == "production"


@lru_cache
def get_settings() -> Settings:
    s = Settings()
    if s.is_production:
        if s.auth_mode != "firebase":
            raise RuntimeError("AUTH_MODE must be 'firebase' in production")
        if s.jwt_secret.startswith("dev-only"):
            raise RuntimeError("JWT_SECRET must be set in production")
    return s
