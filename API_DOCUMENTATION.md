# API documentation

Generated from the FastAPI OpenAPI schema (`python -m scripts.gen_docs`). Interactive docs: `/docs`.
Auth: `Authorization: Bearer <token>` on everything except `/auth/*`, `/billing/plans`, `/media/file`, `/health`.
Errors: JSON `{"detail": ...}`; 401 unauthenticated, 402 plan upgrade needed, 403 forbidden, 404 hidden/not found, 429 rate or quota limit, 503 integration not configured.

## admin

| Method | Path | Summary |
|---|---|---|
| `GET` | `/admin/audit` | Audit Log |
| `GET` | `/admin/flags` | Flags |
| `PUT` | `/admin/flags/{key}` | Set Flag |
| `GET` | `/admin/media/pending` | Pending Media |
| `POST` | `/admin/media/{mid}/{decision}` | Moderate Media |
| `DELETE` | `/admin/moments/{mid}` | Remove Moment |
| `GET` | `/admin/overview` | Overview |
| `PUT` | `/admin/plans/{tier}` | Update Plan |
| `GET` | `/admin/reports` | Reports |
| `POST` | `/admin/reports/{report_id}/{decision}` | Resolve Report |
| `GET` | `/admin/stats` | Stats |
| `DELETE` | `/admin/stories/{sid}` | Remove Story |
| `GET` | `/admin/users` | Users |
| `POST` | `/admin/users/{user_id}/status` | Set Status |
| `POST` | `/admin/users/{user_id}/verify` | Verify User |
| `GET` | `/admin/verifications` | Pending Verifications |
| `POST` | `/admin/verifications/{vid}/review` | Review |

## auth

| Method | Path | Summary |
|---|---|---|
| `GET` | `/auth/export` | Export Data |
| `POST` | `/auth/firebase/register` | Firebase Register |
| `POST` | `/auth/login` | Login |
| `DELETE` | `/auth/me` | Delete Account |
| `POST` | `/auth/register` | Register |

## billing

| Method | Path | Summary |
|---|---|---|
| `POST` | `/billing/dev-grant/{tier}` | Dev Grant |
| `GET` | `/billing/me` | My Subscription |
| `GET` | `/billing/plans` | Plans |
| `POST` | `/billing/verify` | Verify |

## chat

| Method | Path | Summary |
|---|---|---|
| `GET` | `/conversations` | Conversations |
| `DELETE` | `/conversations/{conv_id}` | Delete Conversation |
| `GET` | `/conversations/{conv_id}/messages` | History |
| `POST` | `/conversations/{conv_id}/messages` | Send |
| `POST` | `/conversations/{conv_id}/read` | Mark Read |
| `POST` | `/messages/{msg_id}/react` | React |

## concierge

| Method | Path | Summary |
|---|---|---|
| `POST` | `/concierge/search` | Search |

## content

| Method | Path | Summary |
|---|---|---|
| `POST` | `/moments` | Create Moment |
| `GET` | `/moments` | Moments Feed |
| `DELETE` | `/moments/{mid}` | Delete Moment |
| `POST` | `/moments/{mid}/comments` | Comment |
| `GET` | `/moments/{mid}/comments` | Comments |
| `POST` | `/moments/{mid}/like` | Like Moment |
| `GET` | `/stories` | Story Feed |
| `POST` | `/stories` | Create Story |
| `DELETE` | `/stories/{sid}` | Delete Story |
| `POST` | `/stories/{sid}/react` | React Story |

## discovery

| Method | Path | Summary |
|---|---|---|
| `GET` | `/discover/feed` | Feed |
| `GET` | `/discover/orbit` | Orbit |
| `GET` | `/likes/received` | Likes Received |
| `GET` | `/matches` | Matches |
| `GET` | `/profiles/{user_id}` | Profile Detail |
| `POST` | `/swipe` | Swipe |

## experiences

| Method | Path | Summary |
|---|---|---|
| `POST` | `/conversations/{cid}/date-plans` | Propose |
| `GET` | `/conversations/{cid}/date-plans` | Plans |
| `POST` | `/conversations/{cid}/experiences` | Start |
| `GET` | `/conversations/{cid}/experiences` | List Experiences |
| `POST` | `/conversations/{cid}/love-notes` | Love Note |
| `POST` | `/date-plans/{pid}/{decision}` | Decide Plan |
| `POST` | `/experiences/{eid}/respond` | Respond |

## media

| Method | Path | Summary |
|---|---|---|
| `PUT` | `/me/media/order` | Reorder |
| `DELETE` | `/me/media/{media_id}` | Delete Media |
| `GET` | `/me/verification` | Verification Status |
| `POST` | `/me/verification` | Submit Verification |
| `GET` | `/media/file` | Media File |
| `POST` | `/media/upload` | Upload |

## mystery

| Method | Path | Summary |
|---|---|---|
| `GET` | `/mystery` | List Sessions |
| `POST` | `/mystery/start` | Start |
| `POST` | `/mystery/{sid}/block` | Block |
| `POST` | `/mystery/{sid}/close` | Close |
| `POST` | `/mystery/{sid}/interest` | Interest |
| `POST` | `/mystery/{sid}/report` | Report |
| `POST` | `/mystery/{sid}/reveal` | Reveal |

## nearby

| Method | Path | Summary |
|---|---|---|
| `GET` | `/nearby/list` | Nearby List |
| `GET` | `/nearby/map` | Nearby Map |

## other

| Method | Path | Summary |
|---|---|---|
| `GET` | `/health` | Health |

## profile

| Method | Path | Summary |
|---|---|---|
| `GET` | `/me` | Get Me |
| `GET` | `/me/chemistry-passport` | Chemistry Passport |
| `POST` | `/me/complete-onboarding` | Complete Onboarding |
| `PATCH` | `/me/identity` | Update Identity |
| `PUT` | `/me/location` | Set Location |
| `PUT` | `/me/nearby` | Toggle Nearby |
| `PUT` | `/me/personality` | Set Personality |
| `PATCH` | `/me/profile` | Update Profile |

## social

| Method | Path | Summary |
|---|---|---|
| `POST` | `/block/{user_id}` | Block |
| `DELETE` | `/block/{user_id}` | Unblock |
| `GET` | `/blocks` | List Blocks |
| `GET` | `/follow/requests` | Follow Requests |
| `POST` | `/follow/requests/{user_id}/{decision}` | Decide Follow |
| `POST` | `/follow/{user_id}` | Follow |
| `DELETE` | `/follow/{user_id}` | Unfollow |
| `GET` | `/followers` | Followers |
| `GET` | `/following` | Following |
| `GET` | `/message-requests` | Inbox |
| `POST` | `/message-requests/{req_id}/{decision}` | Decide Request |
| `POST` | `/message-requests/{user_id}` | Send Request |
| `GET` | `/notifications` | Notifications |
| `POST` | `/report/{user_id}` | Report |

## wallet

| Method | Path | Summary |
|---|---|---|
| `POST` | `/billing/consumables/verify` | Verify Consumable |
| `POST` | `/billing/dev-grant-wallet/{key}/{n}` | Dev Grant Wallet |
| `POST` | `/devices` | Register Device |
| `POST` | `/me/boost` | Boost |
| `GET` | `/me/chemistry-insights` | Insights |
| `GET` | `/me/notification-prefs` | Get Prefs |
| `PUT` | `/me/notification-prefs` | Set Prefs |
| `GET` | `/me/profile-optimizer` | Optimizer |
| `PUT` | `/me/travel` | Set Travel |
| `DELETE` | `/me/travel` | Clear Travel |
| `POST` | `/notifications/read-all` | Read All |
| `DELETE` | `/notifications/{nid}` | Delete Notification |
| `POST` | `/notifications/{nid}/read` | Read One |
| `GET` | `/wallet` | Wallet |
