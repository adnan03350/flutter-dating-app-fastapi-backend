# Database schema

Generated from SQLAlchemy models (`python -m scripts.gen_docs`); migrations live in `backend/migrations`.
PostgreSQL 16 with `pgvector` (profile embeddings) and optional `PostGIS`. Locations are stored only as coarse grid cells.

## `audit_logs`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| actor_id | INTEGER | yes |  |
| action | VARCHAR(60) | no |  |
| target | VARCHAR(100) | no |  |
| meta | JSON | no |  |
| created_at | DATETIME | no |  |

## `blocks`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| blocker_id | INTEGER | no | FK → users |
| blocked_id | INTEGER | no | FK → users |
| created_at | DATETIME | no |  |

Constraints/indexes: unique(blocker_id, blocked_id); index ix_blocks_blocked_id(blocked_id); index ix_blocks_blocker_id(blocker_id)

## `conversations`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_a | INTEGER | no | FK → users |
| user_b | INTEGER | no | FK → users |
| origin | VARCHAR(20) | no |  |
| created_at | DATETIME | no |  |
| last_message_at | DATETIME | yes |  |
| deleted_by | JSON | no |  |

Constraints/indexes: unique(user_a, user_b); index ix_conversations_user_a(user_a); index ix_conversations_user_b(user_b)

## `date_plans`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| conversation_id | INTEGER | no | FK → conversations |
| proposer_id | INTEGER | no | FK → users |
| title | VARCHAR(100) | no |  |
| place | VARCHAR(150) | no |  |
| when_at | DATETIME | no |  |
| status | VARCHAR(10) | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: index ix_date_plans_conversation_id(conversation_id)

## `device_tokens`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_id | INTEGER | no | FK → users |
| token | VARCHAR(300) | no | unique |
| platform | VARCHAR(10) | no |  |

Constraints/indexes: unique(token); index ix_device_tokens_user_id(user_id)

## `experiences`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| conversation_id | INTEGER | no | FK → conversations |
| kind | VARCHAR(20) | no |  |
| created_by | INTEGER | no | FK → users |
| state | JSON | no |  |
| status | VARCHAR(10) | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: index ix_experiences_conversation_id(conversation_id)

## `feature_flags`

| Column | Type | Null | Notes |
|---|---|---|---|
| key | VARCHAR(60) | no | PK |
| enabled | BOOLEAN | no |  |

## `follows`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| follower_id | INTEGER | no | FK → users |
| followee_id | INTEGER | no | FK → users |
| status | VARCHAR(10) | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: unique(follower_id, followee_id); index ix_follows_followee_id(followee_id); index ix_follows_follower_id(follower_id)

## `identity_preferences`

| Column | Type | Null | Notes |
|---|---|---|---|
| user_id | INTEGER | no | PK, FK → users |
| gender_identities | JSON | no |  |
| gender_self_described | VARCHAR(60) | yes |  |
| pronouns | VARCHAR(40) | yes |  |
| orientations | JSON | no |  |
| orientation_self_described | VARCHAR(60) | yes |  |
| interested_in | JSON | no |  |
| age_min | INTEGER | no |  |
| age_max | INTEGER | no |  |
| max_distance_km | INTEGER | no |  |

## `likes`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| from_id | INTEGER | no | FK → users |
| to_id | INTEGER | no | FK → users |
| priority | BOOLEAN | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: unique(from_id, to_id); index ix_likes_to_id(to_id); index ix_likes_from_id(from_id)

## `locations`

| Column | Type | Null | Notes |
|---|---|---|---|
| user_id | INTEGER | no | PK, FK → users |
| cell_x | INTEGER | no |  |
| cell_y | INTEGER | no |  |
| nearby_enabled | BOOLEAN | no |  |
| travel_x | INTEGER | yes |  |
| travel_y | INTEGER | yes |  |
| updated_at | DATETIME | no |  |

Constraints/indexes: index ix_loc_cell(cell_x, cell_y)

## `matches`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_a | INTEGER | no | FK → users |
| user_b | INTEGER | no | FK → users |
| created_at | DATETIME | no |  |

Constraints/indexes: unique(user_a, user_b); index ix_matches_user_b(user_b); index ix_matches_user_a(user_a)

## `message_requests`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| from_id | INTEGER | no | FK → users |
| to_id | INTEGER | no | FK → users |
| first_message | VARCHAR(500) | no |  |
| status | VARCHAR(12) | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: unique(from_id, to_id); index ix_message_requests_to_id(to_id); index ix_message_requests_from_id(from_id)

## `messages`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| conversation_id | INTEGER | no | FK → conversations |
| sender_id | INTEGER | no | FK → users |
| kind | VARCHAR(10) | no |  |
| body | TEXT | no |  |
| media_key | VARCHAR(300) | yes |  |
| reactions | JSON | no |  |
| created_at | DATETIME | no |  |
| read_at | DATETIME | yes |  |

Constraints/indexes: index ix_messages_unread(conversation_id, sender_id, read_at); index ix_messages_conversation_id(conversation_id); index ix_messages_created_at(created_at); index ix_messages_conv_id(conversation_id, id)

## `moment_comments`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| moment_id | INTEGER | no | FK → moments |
| user_id | INTEGER | no | FK → users |
| body | VARCHAR(500) | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: index ix_moment_comments_moment_id(moment_id)

## `moment_likes`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| moment_id | INTEGER | no | FK → moments |
| user_id | INTEGER | no | FK → users |

Constraints/indexes: unique(moment_id, user_id); index ix_moment_likes_moment_id(moment_id)

## `moments`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_id | INTEGER | no | FK → users |
| kind | VARCHAR(8) | no |  |
| media_key | VARCHAR(300) | no |  |
| caption | VARCHAR(500) | no |  |
| status | VARCHAR(10) | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: index ix_moments_user_id(user_id); index ix_moments_created_at(created_at)

## `mystery_sessions`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_a | INTEGER | no | FK → users |
| user_b | INTEGER | no | FK → users |
| a_interested | BOOLEAN | no |  |
| b_interested | BOOLEAN | no |  |
| a_reveal | BOOLEAN | no |  |
| b_reveal | BOOLEAN | no |  |
| status | VARCHAR(10) | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: unique(user_a, user_b); index ix_mystery_sessions_user_b(user_b); index ix_mystery_sessions_user_a(user_a)

## `notifications`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_id | INTEGER | no | FK → users |
| kind | VARCHAR(30) | no |  |
| data | JSON | no |  |
| read | BOOLEAN | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: index ix_notifications_user_id(user_id); index ix_notifications_user_read(user_id, read, created_at)

## `passes`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| from_id | INTEGER | no | FK → users |
| to_id | INTEGER | no | FK → users |
| created_at | DATETIME | no |  |

Constraints/indexes: unique(from_id, to_id); index ix_passes_from_id(from_id)

## `personality_responses`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_id | INTEGER | no | FK → users |
| question_key | VARCHAR(60) | no |  |
| answer | VARCHAR(200) | no |  |

Constraints/indexes: unique(user_id, question_key); index ix_personality_responses_user_id(user_id)

## `plan_configs`

| Column | Type | Null | Notes |
|---|---|---|---|
| tier | VARCHAR(20) | no | PK |
| rank | INTEGER | no |  |
| enabled | BOOLEAN | no |  |
| limits | JSON | no |  |
| features | JSON | no |  |

## `profile_embeddings`

| Column | Type | Null | Notes |
|---|---|---|---|
| user_id | INTEGER | no | PK, FK → users |
| vec | JSON | no |  |

## `profile_media`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_id | INTEGER | no | FK → users |
| kind | VARCHAR(10) | no |  |
| storage_key | VARCHAR(300) | no |  |
| position | INTEGER | no |  |
| moderation_status | VARCHAR(15) | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: index ix_profile_media_user_id(user_id)

## `profiles`

| Column | Type | Null | Notes |
|---|---|---|---|
| user_id | INTEGER | no | PK, FK → users |
| display_name | VARCHAR(60) | no |  |
| bio | TEXT | no |  |
| height_cm | INTEGER | yes |  |
| education | VARCHAR(80) | yes |  |
| occupation | VARCHAR(80) | yes |  |
| languages | JSON | no |  |
| relationship_intention | VARCHAR(30) | yes |  |
| interests | JSON | no |  |
| lifestyle | JSON | no |  |
| personality | JSON | no |  |
| prompts | JSON | no |  |
| visibility | JSON | no |  |
| is_private | BOOLEAN | no |  |
| discoverable | BOOLEAN | no |  |
| incognito | BOOLEAN | no |  |
| verified | BOOLEAN | no |  |
| onboarding_complete | BOOLEAN | no |  |
| boosted_until | DATETIME | yes |  |
| notification_prefs | JSON | no |  |
| updated_at | DATETIME | no |  |

Constraints/indexes: index ix_profiles_relationship_intention(relationship_intention); index ix_profiles_discoverable(discoverable, onboarding_complete, incognito)

## `purchases`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_id | INTEGER | no | FK → users |
| store | VARCHAR(10) | no |  |
| product_id | VARCHAR(100) | no |  |
| transaction_id | VARCHAR(200) | no |  |
| verified_at | DATETIME | no |  |
| expires_at | DATETIME | yes |  |

Constraints/indexes: unique(store, transaction_id); index ix_purchases_user_id(user_id)

## `reports`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| reporter_id | INTEGER | no | FK → users |
| target_user_id | INTEGER | no | FK → users |
| reason | VARCHAR(40) | no |  |
| details | VARCHAR(1000) | no |  |
| context | VARCHAR(40) | no |  |
| status | VARCHAR(12) | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: index ix_reports_target_user_id(target_user_id)

## `stories`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_id | INTEGER | no | FK → users |
| kind | VARCHAR(8) | no |  |
| media_key | VARCHAR(300) | no |  |
| caption | VARCHAR(200) | no |  |
| visibility | VARCHAR(10) | no |  |
| expires_at | DATETIME | no |  |
| created_at | DATETIME | no |  |

Constraints/indexes: index ix_stories_user_id(user_id); index ix_stories_expires_at(expires_at)

## `story_reactions`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| story_id | INTEGER | no | FK → stories |
| user_id | INTEGER | no | FK → users |
| emoji | VARCHAR(8) | no |  |

Constraints/indexes: unique(story_id, user_id); index ix_story_reactions_story_id(story_id)

## `usage_counters`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_id | INTEGER | no | FK → users |
| key | VARCHAR(40) | no |  |
| period | VARCHAR(10) | no |  |
| count | INTEGER | no |  |

Constraints/indexes: unique(user_id, key, period); index ix_usage_counters_user_id(user_id)

## `users`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| email | VARCHAR(320) | no | unique |
| password_hash | VARCHAR(100) | yes |  |
| firebase_uid | VARCHAR(128) | yes | unique |
| role | VARCHAR(20) | no |  |
| status | VARCHAR(20) | no |  |
| date_of_birth | DATE | no |  |
| tier | VARCHAR(20) | no |  |
| tier_expires_at | DATETIME | yes |  |
| created_at | DATETIME | no |  |
| last_active_at | DATETIME | no |  |

Constraints/indexes: unique(firebase_uid); index ix_users_email(email)

## `verification_records`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_id | INTEGER | no | FK → users |
| kind | VARCHAR(12) | no |  |
| selfie_key | VARCHAR(300) | no |  |
| status | VARCHAR(10) | no |  |
| reviewer_id | INTEGER | yes |  |
| note | VARCHAR(300) | no |  |
| created_at | DATETIME | no |  |
| reviewed_at | DATETIME | yes |  |

Constraints/indexes: index ix_verification_records_status(status); index ix_verification_records_user_id(user_id)

## `wallet_balances`

| Column | Type | Null | Notes |
|---|---|---|---|
| id | INTEGER | no | PK |
| user_id | INTEGER | no | FK → users |
| key | VARCHAR(20) | no |  |
| balance | INTEGER | no |  |

Constraints/indexes: unique(user_id, key); index ix_wallet_balances_user_id(user_id)
