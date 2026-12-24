<p align="center"><img src="docs/images/banner.png" alt="VEO: Flutter Dating App with FastAPI Backend"></p>

# VEO: Flutter Dating App with FastAPI Backend

Privacy-first dating and social discovery app with chat and nearby. Flutter, Riverpod and FastAPI.

![Flutter](https://img.shields.io/badge/Flutter-02569B?style=flat&logo=flutter&logoColor=white) ![Python](https://img.shields.io/badge/Python-3776AB?style=flat&logo=python&logoColor=white) ![FastAPI](https://img.shields.io/badge/FastAPI-009688?style=flat&logo=fastapi&logoColor=white) ![PostgreSQL](https://img.shields.io/badge/PostgreSQL-4169E1?style=flat&logo=postgresql&logoColor=white)


Inclusive, privacy-first dating & social discovery app. Flutter (Riverpod, GoRouter) + FastAPI + SQLAlchemy.

```
app/       Flutter client  (lib/core, lib/features/{auth,onboarding,discover,nearby,chats,profile})
backend/   FastAPI service (app/models.py schema, app/routers/*, app/services/*, tests/, migrations/)
```

See [DEVELOPMENT_PROGRESS.md](DEVELOPMENT_PROGRESS.md) for exactly what is done, tested and blocked,
[ENVIRONMENT_SETUP.md](ENVIRONMENT_SETUP.md) to run it and configure services, and
[SECURITY_CHECKLIST.md](SECURITY_CHECKLIST.md).

Design principles encoded in code: no fabricated users/scores/purchases; compatibility is a deterministic sum of
declared signals with human-readable reasons; sensitive identity fields default to hidden; location is coarse by
construction; premium never lifts message-request limits.

Interactive API docs: run the backend and open `/docs`.

