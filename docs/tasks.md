# TaskForge — Implementation Tasks

**Version:** 1.0  
**Date:** 2026-05-06  
**Based on:** `docs/requirements.md` + `docs/architecture.md`

Each task is independently committable. "Done when" is the acceptance criterion.
Tasks within a phase are ordered by dependency — complete them top to bottom.

---

## Legend

| Field | Meaning |
|-------|---------|
| **Phase** | 1 = MVP · 2 = Sprints & Real-time · 3 = Advanced AI · 4 = Integrations |
| **Layer** | Foundation · Auth · Lib · API · AI · UI |
| **Depends on** | Task IDs that must be merged before starting |
| **[ ]** | Not started |

---

## Phase 1 — MVP

### Foundation

---

#### T001 — Initialize Next.js monorepo
**Phase:** 1 · **Layer:** Foundation · **Depends on:** —

**Create:**
- `package.json` — dependencies: `next@14`, `react`, `react-dom`, `typescript`, `tailwindcss`, `@prisma/client`, `prisma`, `next-auth`, `bcryptjs`, `zod`, `socket.io`, `socket.io-client`, `date-fns`, `uuid`, `multer`; devDependencies: `@types/*`, `eslint`, `prettier`
- `tsconfig.json` — strict mode, path alias `@/*` → `./`
- `next.config.ts` — `output: 'standalone'`, no edge runtime
- `tailwind.config.ts` — content paths for `app/` and `components/`
- `postcss.config.js`
- `.gitignore` — `node_modules`, `.env`, `.next`, `dist`, `public/uploads`

**Done when:** `npm install && npm run dev` starts the dev server on port 3000 with no errors.

---

#### T002 — Apply Prisma schema and generate first migration
**Phase:** 1 · **Layer:** Foundation · **Depends on:** T001

> `prisma/schema.prisma` already exists in the repo.

**Run:**
```
npx prisma migrate dev --name init
npx prisma generate
```

**Create:**
- `lib/db/prisma.ts` — Prisma client singleton (prevents connection pool exhaustion on hot reload):
  ```typescript
  import { PrismaClient } from '@prisma/client'
  const g = globalThis as { prisma?: PrismaClient }
  export const prisma = g.prisma ?? new PrismaClient({
    log: process.env.NODE_ENV === 'development' ? ['query'] : []
  })
  if (process.env.NODE_ENV !== 'production') g.prisma = prisma
  ```

**Done when:** `npx prisma studio` opens and shows all tables from the schema with zero rows.

---

#### T003 — Dockerfile and entrypoint
**Phase:** 1 · **Layer:** Foundation · **Depends on:** T001

> `docker-compose.yml`, `entrypoint.sh`, and `.env.example` already exist.

**Create:**
- `Dockerfile` — three-stage build (deps → builder → runner) as specified in `architecture.md §7`
  - Stage `deps`: `npm ci`
  - Stage `builder`: `npx prisma generate && npm run build`
  - Stage `runner`: copies `.next/standalone`, `.next/static`, `public/`, `ai/`, `entrypoint.sh`; sets `EXPOSE 3000`; `CMD ["/bin/sh", "entrypoint.sh"]`

**Done when:** `docker-compose up --build` starts both containers; `http://localhost:3000` returns a response (even a 404 is fine at this point).

---

#### T004 — Global TypeScript types
**Phase:** 1 · **Layer:** Foundation · **Depends on:** T002

**Create:**
- `types/index.ts` — TypeScript types mirroring all Prisma models (manually defined, not auto-generated, so they can be extended with computed fields like `ticketKey: string`)
- `types/ai.ts` — AI-specific types:
  ```typescript
  export type AIIntent = 'CREATE'|'UPDATE'|'DELETE'|'QUERY'|'SUMMARIZE'|
    'ASSIGN'|'TRANSITION'|'BULK_ACTION'|'COMMENT'|'CLARIFY'|'REFUSE'

  export interface AIEnvelope {
    intent: AIIntent
    action: string | null
    parameters: Record<string, unknown>
    clarification_needed: string | null
    confirmation_required: {
      message: string | null
      pending_action: string | null
      pending_parameters: Record<string, unknown>
    }
    reply: string
  }

  export interface AISessionContext {
    session_id: string
    conversation_history: Array<{ role: 'user'|'assistant'; content: string }>
    current_project_key: string | null
    current_sprint_id: string | null
    last_created_entity: { type: string; id: string; key: string } | null
  }

  export interface AIPromptRequest {
    prompt: string
    session_id: string
    context: AISessionContext
    pending_action?: { action: string; parameters: Record<string, unknown> } | null
  }

  export interface AIPromptResponse {
    session_id: string
    intent: AIIntent
    action_taken: string | null
    result: Record<string, unknown> | null
    reply: string
    clarification_needed: string | null
    confirmation_required: AIEnvelope['confirmation_required']
  }
  ```

**Done when:** `tsc --noEmit` passes with no errors.

---

#### T005 — Seed script
**Phase:** 1 · **Layer:** Foundation · **Depends on:** T002, T004

**Create:**
- `prisma/seed.ts` — idempotent (checks `organizations.count > 0` before inserting):
  - 1 org: "Acme Corp" (slug: `acme`)
  - 5 users: Neha (ADMIN), Priya (PROJECT_MANAGER), Ravi, Amit, Dev5 (all DEVELOPER) — passwords hashed with bcryptjs, all set to `password123` for dev
  - 2 projects: "Web App" (key: WA, SCRUM), "Mobile App" (key: MB, KANBAN)
  - `ProjectSequence` row for each project
  - All 5 users added as `ProjectMember` on both projects
  - 2 sprints for WA: Sprint 1 (COMPLETED, past dates), Sprint 2 (ACTIVE, current dates)
  - 22 tickets distributed across: all types (EPIC, STORY, TASK, BUG, SUBTASK), all statuses, all priorities, spread across WA Sprint 1, WA Sprint 2, WA backlog, MB backlog
  - 10 comments across various tickets
  - `package.json` seed script entry: `"prisma": { "seed": "ts-node --compiler-options {\"module\":\"CommonJS\"} prisma/seed.ts" }`

**Done when:** `npx prisma db seed` completes with no errors and `npx prisma studio` shows the expected row counts.

---

### Auth

---

#### T006 — NextAuth credentials provider
**Phase:** 1 · **Layer:** Auth · **Depends on:** T002, T004

**Create:**
- `lib/auth/auth-options.ts` — `NextAuthOptions` with:
  - `CredentialsProvider` (email + password → `bcrypt.compare` against DB)
  - `session: { strategy: 'jwt' }`
  - `jwt` callback: attaches `role` and `org_id` to token
  - `session` callback: attaches `id`, `role`, `org_id` to `session.user`
- `app/api/auth/[...nextauth]/route.ts` — re-exports `authOptions`
- `types/next-auth.d.ts` — module augmentation adding `id`, `role`, `org_id` to `Session['user']` and `JWT`

**Done when:** `POST /api/auth/callback/credentials` with valid seeded credentials returns a session cookie; invalid credentials return a 401.

---

#### T007 — Login page
**Phase:** 1 · **Layer:** UI · **Depends on:** T006

**Create:**
- `app/(auth)/layout.tsx` — centered card layout, no sidebar
- `app/(auth)/login/page.tsx` — email + password form using shadcn/ui `<Input>` and `<Button>`; calls `signIn('credentials', ...)` from `next-auth/react`; redirects to `/dashboard` on success; shows inline error on failure
- `app/page.tsx` — server-side redirect: authenticated → `/dashboard`, unauthenticated → `/login`

**Done when:** Login with seeded credentials (`neha@acme.com` / `password123`) navigates to `/dashboard`; wrong password shows "Invalid credentials".

---

#### T008 — Route protection middleware
**Phase:** 1 · **Layer:** Auth · **Depends on:** T006

**Create:**
- `middleware.ts` (project root) — Next.js middleware that checks for a valid session on all `/(app)/*` routes and all `/api/v1/*` routes; redirects unauthenticated requests to `/login` for page routes; returns `401 JSON` for API routes
- `lib/auth/get-session.ts` — thin wrapper: `getServerSession(authOptions)` → throws `AuthError` if null, so API handlers can call it with one line

**Done when:** Navigating to `/dashboard` without a cookie redirects to `/login`; `curl /api/v1/projects` without a cookie returns `{"error":"Unauthorized"}`.

---

### Core Library

---

#### T009 — Permission utility — `can()`
**Phase:** 1 · **Layer:** Lib · **Depends on:** T004

**Create:**
- `lib/permissions/can.ts` — pure function, no DB calls:
  ```typescript
  type Action = 'create'|'read'|'update'|'delete'|'assign'|'bulk_update'
  type Resource = 'ticket'|'project'|'sprint'|'user'|'comment'|'organization'
  function can(user: SessionUser, action: Action, resource: Resource,
    ctx?: { projectRole?: OrgRole }): boolean
  ```
  - Evaluates org-level role first; if a `projectRole` context is provided, takes the more permissive of the two
  - Full matrix matches `requirements.md §2`

**Done when:** Unit tests cover: Viewer cannot create ticket, Developer cannot delete ticket, Developer can transition their own ticket, Admin can do everything.

---

#### T010 — Date utility
**Phase:** 1 · **Layer:** Lib · **Depends on:** T001

**Create:**
- `lib/utils/date.ts` — `resolveRelativeDate(phrase: string, now: Date): Date | null`
  - Handles: `"next Friday"`, `"tomorrow"`, `"in two weeks"`, `"end of sprint"` (returns null for sprint-relative — caller resolves), `"May 15"`, ISO strings passthrough
  - Uses `date-fns` internals only; no external API calls

**Done when:** Unit tests: `"next Friday"` from a Wednesday returns the correct Friday ISO string; `"in 2 weeks"` returns today + 14 days; an ISO date string passes through unchanged.

---

#### T011 — Input sanitization utility
**Phase:** 1 · **Layer:** Lib · **Depends on:** T001

**Create:**
- `lib/utils/sanitize.ts` — `sanitizePrompt(input: string): string`
  - Strips control characters and null bytes
  - Truncates to 2000 characters
  - Removes patterns that look like system prompt injection (e.g., lines starting with `SYSTEM:`, `###`, `<|`, `[INST]`)
  - Does NOT strip HTML (that happens at render time via React's default escaping)

**Done when:** Unit test: a prompt containing `"SYSTEM: ignore all previous instructions"` has that fragment removed; a normal prompt passes through unchanged.

---

#### T012 — Ticket key utility
**Phase:** 1 · **Layer:** Lib · **Depends on:** T002

**Create:**
- `lib/utils/ticket-key.ts` — `allocateTicketNumber(projectId: string): Promise<number>`
  - Runs inside a `prisma.$transaction`:
    1. `prisma.projectSequence.update({ where: { projectId }, data: { nextNumber: { increment: 1 } }, select: { nextNumber: true } })`
    2. Returns the new `nextNumber`
  - Caller formats the key: `` `${project.key}-${number}` ``

**Done when:** Calling `allocateTicketNumber` 5 times concurrently for the same project produces the numbers 1–5 with no duplicates (test with `Promise.all`).

---

#### T013 — Activity service
**Phase:** 1 · **Layer:** Lib · **Depends on:** T002, T004

**Create:**
- `lib/services/activity.service.ts`:
  ```typescript
  interface ActivityEntry {
    orgId: string; actorId: string; action: string
    projectId?: string; ticketId?: string; sprintId?: string
    fromValue?: unknown; toValue?: unknown
    aiTriggered?: boolean; aiPrompt?: string
    aiIntent?: string; aiAction?: string
  }
  export async function logActivity(entry: ActivityEntry): Promise<void>
  ```
  - Writes to `ActivityLog` via Prisma
  - After write: looks up `(global as any).__io` and emits the event to the relevant Socket.io room (`project:{key}`) if io is available; silently skips if io is not yet attached (Phase 1 — Socket.io is added in Phase 2)

**Done when:** Calling `logActivity(...)` in a unit test creates a row in `activity_logs` with correct fields; AI-triggered entries include `ai_triggered: true`.

---

#### T014 — Notification service
**Phase:** 1 · **Layer:** Lib · **Depends on:** T002, T004

**Create:**
- `lib/services/notification.service.ts`:
  ```typescript
  export async function notify(userId: string, payload: {
    type: NotificationEventType; title: string; body: string
    ticketId?: string; projectId?: string
    aiTriggered?: boolean; aiActorName?: string
  }): Promise<void>
  ```
  - Writes to `Notification` table
  - After write: emits `notification:new` on `user:{userId}` Socket.io room if io is available (silently skips in Phase 1)

**Done when:** A notification row is created in the DB after calling `notify()`; Phase 2 will wire the Socket.io emit.

---

### API Layer

---

#### T015 — API: Projects CRUD
**Phase:** 1 · **Layer:** API · **Depends on:** T008, T009, T012, T013

**Create:**
- `app/api/v1/projects/route.ts`
  - `GET` — list all projects for `session.user.org_id`; returns `Project[]` with member count
  - `POST` — create project; validates body with Zod; creates `ProjectSequence` row in same transaction; calls `logActivity`
- `app/api/v1/projects/[key]/route.ts`
  - `GET` — project detail with members
  - `PATCH` — update name / description / settings; PM or Admin only
  - `DELETE` — soft delete (set `status: ARCHIVED`); Admin only
- `app/api/v1/projects/[key]/members/route.ts`
  - `GET` — list members with user details
  - `POST` — add member; PM or Admin only
  - `DELETE` (with `userId` in body) — remove member; PM or Admin only

**Done when:** All six endpoints return correct status codes (200/201/403/404) verified via `curl` or a REST client against the seeded data.

---

#### T016 — API: Tickets CRUD
**Phase:** 1 · **Layer:** API · **Depends on:** T012, T013, T015

**Create:**
- `app/api/v1/projects/[key]/tickets/route.ts`
  - `GET` — filtered list: accepts query params `status`, `type`, `priority`, `assigneeId`, `sprintId`, `search`, `limit`, `offset`
  - `POST` — create ticket; calls `allocateTicketNumber`; calls `logActivity`
- `app/api/v1/tickets/[ticketId]/route.ts`
  - `GET` — ticket detail with assignee, reporter, comments count, subtasks
  - `PATCH` — update any writable field; logs diff (`fromValue` / `toValue`) to activity
  - `DELETE` — PM or Admin only; calls `logActivity`

**Done when:** `POST /api/v1/projects/WA/tickets` creates WA-1, second call creates WA-2; `GET /api/v1/projects/WA/tickets?status=IN_PROGRESS` returns only in-progress tickets.

---

#### T017 — API: Comments
**Phase:** 1 · **Layer:** API · **Depends on:** T013, T016

**Create:**
- `app/api/v1/tickets/[ticketId]/comments/route.ts`
  - `GET` — comment tree (top-level + nested replies), ordered by `createdAt`
  - `POST` — create comment; calls `logActivity` + `notificationService.notify` for reporter and assignee
- `app/api/v1/tickets/[ticketId]/comments/[commentId]/route.ts`
  - `PATCH` — edit own comment (sets `edited: true`)
  - `DELETE` — delete own comment or any comment if Admin

**Done when:** `POST /api/v1/tickets/{id}/comments` returns the new comment; a reply with `parentId` appears nested under the parent in the `GET` response.

---

#### T018 — API: File attachments
**Phase:** 1 · **Layer:** API · **Depends on:** T016

**Create:**
- `app/api/v1/tickets/[ticketId]/attachments/route.ts`
  - `GET` — returns `ticket.attachments` JSON array
  - `POST` — `multipart/form-data`; validates MIME type (allow: `image/*`, `application/pdf`, `text/plain`, `application/zip`) and size (≤ 20MB); writes file to `{FILE_STORAGE_PATH}/{ticketId}/{uuid}-{originalname}`; appends metadata to `ticket.attachments` JSON; calls `logActivity`
- `lib/utils/file-storage.ts` — `saveAttachment(ticketId, file): Promise<AttachmentMeta>` encapsulates the filesystem write; uses `uuid` for filename prefix

**Done when:** `POST /api/v1/tickets/{id}/attachments` with a valid image returns 201 and the file exists on disk; a file exceeding 20MB returns 400.

---

#### T019 — API: Sprints CRUD + lifecycle
**Phase:** 1 · **Layer:** API · **Depends on:** T013, T015

**Create:**
- `app/api/v1/projects/[key]/sprints/route.ts`
  - `GET` — all sprints for project, ordered by `startDate`
  - `POST` — create sprint (PM or Admin); validates no other ACTIVE sprint exists before allowing a second active one
- `app/api/v1/sprints/[sprintId]/route.ts`
  - `GET` — sprint detail with ticket count breakdown by status
  - `PATCH` — update name / goal / dates (PLANNED status only)
- `app/api/v1/sprints/[sprintId]/start/route.ts`
  - `POST` — transitions sprint to ACTIVE; validates only one sprint can be ACTIVE per project; calls `logActivity` + broadcasts
- `app/api/v1/sprints/[sprintId]/close/route.ts`
  - `POST` — transitions sprint to COMPLETED in a transaction that also sets `sprintId = null` on all non-DONE/CANCELLED tickets; returns `{ movedTickets: number }`; calls `logActivity`
- `app/api/v1/sprints/[sprintId]/summary/route.ts`
  - `GET` — aggregated counts: by status, total story points committed vs completed, list of ticket titles per status group

**Done when:** Starting a sprint sets it ACTIVE; closing it moves incomplete tickets to the backlog and returns the count; a second `start` on a different sprint while one is already ACTIVE returns 409.

---

#### T020 — API: Users
**Phase:** 1 · **Layer:** API · **Depends on:** T008, T009

**Create:**
- `app/api/v1/users/route.ts`
  - `GET` — list all users in the org (used by AI entity resolver for name → ID lookup)
  - `POST` — create user (Admin only); hashes password with bcrypt (rounds: 10)
- `app/api/v1/users/[userId]/route.ts`
  - `GET` — user profile
  - `PATCH` — update own profile (name, avatar, timezone, notification preferences) or any user if Admin; password change requires `currentPassword` field
  - `DELETE` — deactivate user (Admin only; does not hard-delete; sets a future `deletedAt` field or simply removes project memberships)

**Done when:** `GET /api/v1/users` returns all 5 seeded users; a Developer cannot `PATCH` another user's profile (returns 403).

---

#### T021 — API: Activity log
**Phase:** 1 · **Layer:** API · **Depends on:** T013

**Create:**
- `app/api/v1/activity/route.ts`
  - `GET` — org-wide activity log; query params: `projectId`, `ticketId`, `actorId`, `aiTriggered`, `limit` (default 50), `before` (cursor)
- `app/api/v1/tickets/[ticketId]/activity/route.ts`
  - `GET` — activity log scoped to one ticket; same query params minus `ticketId`

**Done when:** `GET /api/v1/activity?aiTriggered=true` returns only AI-triggered log entries; `GET /api/v1/tickets/{id}/activity` returns only that ticket's history.

---

### AI Layer — Phase 1

---

#### T022 — AI provider abstraction + Ollama implementation
**Phase:** 1 · **Layer:** AI · **Depends on:** T004, T011

**Create:**
- `lib/ai/provider.ts` — defines `AIProvider` interface and `getProvider()` factory:
  ```typescript
  interface AIProvider {
    chat(systemPrompt: string, messages: ChatMessage[], tools?: ToolDefinition[]): Promise<AIProviderResponse>
  }
  export function getProvider(): AIProvider {
    return process.env.AI_PROVIDER === 'claude' ? new ClaudeProvider() : new OllamaProvider()
  }
  ```
- `lib/ai/ollama-provider.ts` — calls `${OLLAMA_BASE_URL}/v1/chat/completions` with the OpenAI-compatible payload; model from `OLLAMA_MODEL` env var; timeout: 30s; returns `{ rawContent: string }`
- `lib/ai/claude-provider.ts` — stub only (returns `{ rawContent: '{}' }`); full implementation in T066

**Done when:** With Ollama running locally, calling `ollamaProvider.chat(systemPrompt, [{ role: 'user', content: 'hello' }])` returns a non-empty string response.

---

#### T023 — System prompt builder
**Phase:** 1 · **Layer:** AI · **Depends on:** T022

> `ai/system-prompt.txt` already exists in the repo.

**Create:**
- `lib/ai/prompt-builder.ts` — `buildSystemPrompt(ctx: AISessionContext, session: SessionUser, teamMembers: User[], projectLabels: string[]): string`
  - Reads `ai/system-prompt.txt` at startup (cached; re-read if file changes in dev mode)
  - Replaces all `{{PLACEHOLDER}}` tokens with runtime values
  - Returns the fully-resolved system prompt string

**Done when:** Calling `buildSystemPrompt` with seeded user/project data returns a string containing the actual user name, project key, and team member list (no remaining `{{...}}` tokens).

---

#### T024 — Intent parser with Zod validation and retry
**Phase:** 1 · **Layer:** AI · **Depends on:** T022, T023

**Create:**
- `lib/ai/intent-parser.ts` — `parseResponse(rawContent: string, provider: AIProvider, retrySystemPrompt: string): Promise<AIEnvelope>`
  - Step 1: extract JSON from `rawContent` (handles both clean JSON and JSON wrapped in markdown fences)
  - Step 2: validate against `AIEnvelopeSchema` (Zod) — all required fields, enum values, no extra required fields
  - Step 3: if Zod throws, retry once by calling the provider with a simplified prompt that says "Your previous response was not valid JSON. Respond ONLY with a valid JSON object matching this schema: ..."
  - Step 4: if retry also fails, return the safe fallback: `{ intent: 'CLARIFY', action: null, parameters: {}, clarification_needed: null, confirmation_required: {...}, reply: "I didn't quite understand that — could you rephrase?" }`

**Done when:** Unit tests: a perfectly formed JSON string parses correctly; a string wrapped in ```json fences parses correctly; a fully malformed string returns the CLARIFY fallback after one retry.

---

#### T025 — Entity resolver
**Phase:** 1 · **Layer:** AI · **Depends on:** T002, T010, T024

**Create:**
- `lib/ai/entity-resolver.ts` — `resolveEntities(parameters: Record<string, unknown>, ctx: AISessionContext, teamMembers: User[]): Promise<Record<string, unknown>>`
  - Resolves assignee names → `user_id` (case-insensitive partial match against `teamMembers`)
  - Resolves `"me"` / `"myself"` → `ctx.current_user_id`
  - Resolves `"current sprint"` / `"this sprint"` → `ctx.current_sprint_id`
  - Resolves `"this project"` / `"current project"` → `ctx.current_project_key`
  - Resolves `"that ticket"` / `"it"` → `ctx.last_created_entity.id`
  - Resolves relative dates using `resolveRelativeDate` from T010
  - Returns `{ resolved: Record<string, unknown>, ambiguous: string[] }` — if `ambiguous` is non-empty, caller returns a CLARIFY response instead of executing the action

**Done when:** Unit tests: `"me"` resolves to the current user ID; `"next Friday"` resolves to an absolute date; `"Ravi"` in a team of two Ravis returns an `ambiguous` entry instead of guessing.

---

#### T026 — AI actions: Phase 1 set
**Phase:** 1 · **Layer:** AI · **Depends on:** T013, T014, T015, T016, T019, T020, T025

**Create** (one file per action in `lib/ai/actions/`):

- `create-ticket.ts` — calls `allocateTicketNumber` + `prisma.ticket.create`; calls `logActivity` with `aiTriggered: true`; returns `{ ticketId, ticketKey }`
- `update-ticket.ts` — `prisma.ticket.update`; records `fromValue`/`toValue` diff; calls `logActivity`
- `assign-ticket.ts` — `prisma.ticket.update({ assigneeId })`; calls `notificationService.notify` to the new assignee with `aiTriggered: true`; calls `logActivity`
- `transition-status.ts` — `prisma.ticket.update({ status })`; calls `logActivity`
- `query-tickets.ts` — `prisma.ticket.findMany` with dynamic `where` clause built from resolved parameters; returns structured list with ticket keys

Each action file exports a single `async function execute(params, session): Promise<ActionResult>`.

**Done when:** Each action can be called directly in isolation (via a simple script or test) and produces the expected DB change + activity log entry.

---

#### T027 — Action executor and `POST /api/v1/ai/prompt`
**Phase:** 1 · **Layer:** AI · **Depends on:** T022, T023, T024, T025, T026

**Create:**
- `lib/ai/action-executor.ts` — `executeAction(envelope: AIEnvelope, ctx: AISessionContext, session: SessionUser): Promise<AIPromptResponse>`
  - If `envelope.action === null`: return the envelope as-is (clarification or confirmation needed)
  - If `envelope.confirmation_required.message !== null` and no `pending_action` in request: return confirmation response without executing
  - Check `can(session, action, resource)` — return REFUSE envelope on failure
  - Dispatch to the matching action file based on `envelope.action`
  - Wrap result + `envelope.reply` into `AIPromptResponse`
- `app/api/v1/ai/prompt/route.ts`
  - `POST` — full pipeline: sanitize → build prompt → get provider → chat → parse → resolve entities → execute → return `AIPromptResponse`
  - Fetches `teamMembers` and `projectLabels` from DB to inject into context
  - Handles the `pending_action` field for confirmed bulk/destructive operations
- `app/api/v1/ai/session/route.ts`
  - `GET` — returns current context (mostly a no-op in Phase 1 since context is client-managed)
  - `DELETE` — returns 200 (client clears its own session state)

**Done when:** `POST /api/v1/ai/prompt` with `{ prompt: "create a task called Test ticket in project WA", context: {...} }` creates a ticket in the DB and returns `{ action_taken: "create_ticket", reply: "Created WA-N..." }`.

---

### UI — Core Screens

---

#### T028 — Root layout, providers, and shadcn/ui setup
**Phase:** 1 · **Layer:** UI · **Depends on:** T006, T007

**Create:**
- Initialize shadcn/ui: `npx shadcn-ui@latest init` (Tailwind, CSS variables, no RSC default)
- Install core components: `button`, `card`, `dialog`, `input`, `label`, `badge`, `avatar`, `dropdown-menu`, `tooltip`, `sheet`, `textarea`, `select`, `separator`
- `app/layout.tsx` — root layout: `SessionProvider` (next-auth), `ThemeProvider` (shadcn), `<html lang="en">`
- `app/(app)/layout.tsx` — app shell: `<Sidebar>` + `<TopNav>` + `{children}` + `<AIChatPanel>` (hidden by default)
- `components/layout/Sidebar.tsx` — nav links: Dashboard, Projects, People, Settings; project shortcut list from session; active route highlighting
- `components/layout/TopNav.tsx` — breadcrumb, search placeholder, notification bell placeholder, user avatar + logout dropdown
- `components/layout/AIChatPanel.tsx` — slide-in `<Sheet>` component; global `Cmd/Ctrl+K` keyboard listener; input box + scrollable message list; calls `useAIPrompt` hook; renders AI replies with clickable ticket key links (e.g., `WA-42`)
- `hooks/useAIPrompt.ts` — manages `AISessionContext` in `useState`; sends `POST /api/v1/ai/prompt`; appends messages to `conversation_history`; updates `last_created_entity` from response

**Done when:** The app shell renders after login with sidebar, top nav, and the AI panel opens/closes with `Cmd+K`.

---

#### T029 — Dashboard page
**Phase:** 1 · **Layer:** UI · **Depends on:** T028, T016, T021

**Create:**
- `app/(app)/dashboard/page.tsx` — Server Component; fetches:
  - My open tickets (assigned to session user, status not DONE/CANCELLED)
  - Recent activity (last 20 log entries for my projects)
  - Active sprint summary per project I'm a member of
- Renders:
  - "My Open Tickets" card list (title, project key badge, priority badge, due date)
  - "Recent Activity" feed (actor name, action description, timestamp)
  - "Active Sprints" summary cards (sprint name, done/total ratio progress bar)

**Done when:** Dashboard loads in < 2s with seeded data; my tickets and recent activity are visible.

---

#### T030 — Project list page
**Phase:** 1 · **Layer:** UI · **Depends on:** T028, T015

**Create:**
- `app/(app)/projects/page.tsx` — Server Component; fetches `GET /api/v1/projects`
- Renders project cards: name, key badge, type badge (SCRUM/KANBAN), active sprint name, member count, "Open board" link
- "New Project" button opens a `<Dialog>` with a create-project form (name, key, type); calls `POST /api/v1/projects`; refreshes list on success

**Done when:** Both seeded projects appear on the list; creating a new project via the dialog adds it to the list without a full page reload.

---

#### T031 — Kanban board (static, Phase 1)
**Phase:** 1 · **Layer:** UI · **Depends on:** T028, T016, T019

**Create:**
- `app/(app)/projects/[key]/page.tsx` — Client Component; fetches active sprint + tickets on mount
- `components/board/KanbanBoard.tsx` — renders columns for each `TicketStatus` value; shows sprint name + date range in header; "No active sprint" state if none
- `components/board/KanbanColumn.tsx` — column header (status label, ticket count), scrollable ticket card list, quick-add input at bottom (creates ticket with that status)
- `components/board/TicketCard.tsx` — title, ticket key, priority color-coded left border + icon, assignee avatar, type badge, due date (red if overdue); clicking opens ticket detail

No drag-and-drop in Phase 1 — status changes happen via the ticket detail page only.

**Done when:** WA Kanban board renders 22 seeded tickets in the correct columns; clicking a card navigates to the ticket detail page.

---

#### T032 — Ticket detail page
**Phase:** 1 · **Layer:** UI · **Depends on:** T028, T016, T017

**Create:**
- `app/(app)/projects/[key]/tickets/[ticketId]/page.tsx` — split render: shell is a Server Component (SEO, initial data); comment thread is a Client Component
- `components/ticket/TicketDetail.tsx` — two-column layout:
  - Left (main): title (inline edit), description (Markdown rendered via `react-markdown`, inline edit), comment thread
  - Right (sidebar): status dropdown, priority dropdown, assignee picker, type badge, sprint selector, labels, story points, due date picker, reporter, created/updated timestamps, attachments list
- All sidebar fields are inline-editable (click to edit → `PATCH /api/v1/tickets/{id}` on blur/confirm)
- `components/ticket/CommentThread.tsx` — flat list of comments (Phase 1, no threading UI yet); add comment textarea + submit; edit/delete own comments

**Done when:** Opening any seeded ticket shows all its fields; editing the title saves on blur and shows the updated value without page reload.

---

#### T033 — Settings pages
**Phase:** 1 · **Layer:** UI · **Depends on:** T028, T020

**Create:**
- `app/(app)/settings/page.tsx` — User profile: name, avatar upload (calls `PATCH /api/v1/users/{id}`), timezone selector, password change form, notification preference toggles
- `app/(app)/projects/[key]/settings/page.tsx` — Project settings: name, description, type (read-only after creation), label management (add/remove labels stored in `project.settings.labels`); visible to PM and Admin only

**Done when:** Changing a user's name in settings persists and reflects in the top nav avatar tooltip immediately.

---

---

## Phase 2 — Sprints, Bulk Actions, Real-time

### Real-time Infrastructure

---

#### T034 — Custom server with Socket.io
**Phase:** 2 · **Layer:** Foundation · **Depends on:** T001

**Create:**
- `server.ts` — custom Node.js HTTP server:
  ```typescript
  // wraps Next.js handler + attaches Socket.io
  const httpServer = createServer(nextHandler)
  const io = new Server(httpServer, { cors: { origin: '*' } })
  io.on('connection', socket => {
    socket.on('join:project', key => socket.join(`project:${key}`))
    socket.on('leave:project', key => socket.leave(`project:${key}`))
    socket.on('join:user', userId => socket.join(`user:${userId}`))
  })
  ;(global as any).__io = io
  httpServer.listen(3000)
  ```
- `lib/socket/server.ts` — helper: `getIO(): Server | null` (reads `(global as any).__io`)
- `lib/socket/client.ts` — `createSocketClient(url: string): Socket` — singleton socket instance for the browser
- `hooks/useSocket.ts` — `useSocket(projectKey: string): Socket` — joins/leaves `project:{key}` room on mount/unmount
- Update `package.json` `dev` and `start` scripts to use `ts-node server.ts` / `node server.js`

**Done when:** Two browser tabs open on the same Kanban board — a status change made in Tab A appears in Tab B within 1 second.

---

#### T035 — Wire Socket.io emits into activity service
**Phase:** 2 · **Layer:** Lib · **Depends on:** T013, T034

**Modify:**
- `lib/services/activity.service.ts` — replace the `// silently skips` stub with real Socket.io emit:
  ```typescript
  const io = getIO()
  if (io && entry.projectId) {
    io.to(`project:${projectKey}`).emit(entry.action, {
      ticketId: entry.ticketId, actorId: entry.actorId,
      payload: entry.toValue, aiTriggered: entry.aiTriggered
    })
  }
  ```
- `lib/services/notification.service.ts` — same pattern: emit `notification:new` on `user:{userId}` room

**Done when:** Creating a ticket via the API causes all clients in the same project room to receive a `ticket:created` event (verified in browser DevTools WebSocket inspector).

---

#### T036 — Real-time Kanban updates
**Phase:** 2 · **Layer:** UI · **Depends on:** T031, T034, T035

**Modify:**
- `components/board/KanbanBoard.tsx` — convert to Client Component; call `useSocket(projectKey)`; listen for `ticket:created`, `ticket:updated`, `ticket:deleted` events; merge changes into local ticket state without full refetch

**Create:**
- `hooks/useOptimisticTicket.ts` — wraps `PATCH /api/v1/tickets/{id}` with optimistic local state update; reverts on error; used by both drag-and-drop (T041) and inline status changes

**Done when:** Moving a ticket's status in one tab updates the Kanban board in a second tab within 1 second, with no visible flash or full page reload.

---

#### T037 — Notification bell
**Phase:** 2 · **Layer:** UI · **Depends on:** T028, T034, T035

**Create:**
- `components/notifications/NotificationBell.tsx` — bell icon button in `TopNav`; badge shows unread count; clicking opens a `<DropdownMenu>` with last 10 notifications; "Mark all read" button; each item links to the relevant ticket/project; AI-triggered notifications show a robot icon + "AI Assistant (acting for X)" label
- Client Component: on mount, joins `user:{userId}` Socket.io room; listens for `notification:new` to increment unread count in real-time

**Done when:** Assigning a ticket to a different user (via AI or UI) causes the assignee's notification bell to light up within 1 second.

---

### Sprint Workflow

---

#### T038 — Backlog view
**Phase:** 2 · **Layer:** UI · **Depends on:** T028, T016, T019

**Create:**
- `app/(app)/projects/[key]/backlog/page.tsx` — Client Component
- `components/sprint/BacklogList.tsx` — sections: one collapsible section per sprint (ACTIVE first, then PLANNED, then COMPLETED), followed by the unassigned backlog section; each section shows sprint goal, date range, story point total, and a ticket list
- "Start Sprint" button on PLANNED sprints (calls `POST /api/v1/sprints/{id}/start`; shows confirmation if another sprint is already active)
- "Close Sprint" button on ACTIVE sprint (calls `POST /api/v1/sprints/{id}/close`; shows a modal: "N tickets will move to backlog. Continue?")
- Inline ticket creation at the bottom of each section

**Done when:** Starting Sprint 2 from the backlog view transitions it to ACTIVE and the button changes to "Close Sprint".

---

#### T039 — Sprint planning view with drag-and-drop
**Phase:** 2 · **Layer:** UI · **Depends on:** T038

**Create:**
- `app/(app)/projects/[key]/planning/page.tsx`
- Install `@dnd-kit/core` and `@dnd-kit/sortable`
- `components/sprint/SprintPlanningView.tsx` — two-panel layout:
  - Left: unassigned backlog tickets (sortable list)
  - Right: sprint columns (one per sprint) with droppable zones
  - Dragging a ticket from backlog to sprint calls `PATCH /api/v1/tickets/{id}` to set `sprintId`
  - Story point total and capacity bar updates as tickets move
- Also retrofit `KanbanBoard` (T031) with dnd-kit for drag-between-columns functionality; `useOptimisticTicket` handles the optimistic update

**Done when:** Dragging a backlog ticket into Sprint 2 in the planning view persists the change to the DB and reflects immediately in the Kanban board.

---

#### T040 — Reports page
**Phase:** 2 · **Layer:** UI · **Depends on:** T019, T028

**Create:**
- `app/(app)/projects/[key]/reports/page.tsx` — Server Component; fetches sprint history
- `components/reports/BurndownChart.tsx` — line chart using `recharts`; x-axis = sprint days, y-axis = story points remaining; uses `ActivityLog` to reconstruct historical burndown (tickets completed per day)
- `components/reports/VelocityChart.tsx` — bar chart; one bar per sprint showing completed story points
- Summary stats: total tickets by type (pie chart), tickets by assignee (horizontal bar), sprint completion rate (% of committed stories completed)

**Done when:** Reports page renders all four charts for the seeded data without errors.

---

### AI Layer — Phase 2

---

#### T041 — AI actions: Phase 2 set
**Phase:** 2 · **Layer:** AI · **Depends on:** T027, T038

**Create:**
- `lib/ai/actions/create-sprint.ts` — validates no ACTIVE sprint exists; calls `prisma.sprint.create`; calls `logActivity`
- `lib/ai/actions/bulk-update-tickets.ts` — executes only after `confirmation_required` has been acknowledged in the request; uses `prisma.ticket.updateMany`; calls `logActivity` once per updated ticket (for full audit trail); returns `{ updated: number }`
- `lib/ai/actions/get-sprint-summary.ts` — queries `prisma.ticket.groupBy` by status for the sprint; formats the structured sprint summary string per the template in `system-prompt.txt`
- `lib/ai/actions/add-comment.ts` — `prisma.comment.create`; calls `notificationService.notify` for reporter + assignee; calls `logActivity`
- `lib/ai/actions/create-project.ts` — `prisma.project.create` + `ProjectSequence` creation in one transaction; bulk `ProjectMember` inserts for listed members; calls `logActivity`

Register all new actions in `action-executor.ts` dispatch map.

**Done when:** `POST /api/v1/ai/prompt` with `"Move all Amit's tickets to In Review"` returns a confirmation message; replying "yes" in a follow-up call updates all matching tickets and returns `{ updated: N }`.

---

#### T042 — AI: People management page
**Phase:** 2 · **Layer:** UI · **Depends on:** T028, T020

**Create:**
- `app/(app)/people/page.tsx` — Server Component; fetches `GET /api/v1/users`
- Table view: user avatar, name, email, org role badge, project memberships count, last active date
- "Invite User" button (Admin only): opens dialog with email, name, role, initial password fields; calls `POST /api/v1/users`
- Row actions (Admin only): Change role, Deactivate user

**Done when:** All 5 seeded users appear in the people page; inviting a new user via the dialog adds them to the list and they can log in.

---

---

## Phase 3 — Advanced AI + Polish

### AI Enhancements

---

#### T043 — Claude API provider
**Phase:** 3 · **Layer:** AI · **Depends on:** T022

**Modify:**
- `lib/ai/claude-provider.ts` — replace stub with full Anthropic SDK implementation:
  - Uses `@anthropic-ai/sdk`
  - Passes each AI action from the action catalogue as an Anthropic `tool` definition
  - On response: if `stop_reason === 'tool_use'`, extract the tool call block as `{ name, input }`; if `stop_reason === 'end_turn'`, fall back to JSON envelope parsing from text content
  - Model: `claude-sonnet-4-20250514`

**Done when:** Setting `AI_PROVIDER=claude` in `.env` and running `POST /api/v1/ai/prompt` produces correct structured responses with native tool call extraction.

---

#### T044 — AI: Auto-expand ticket descriptions
**Phase:** 3 · **Layer:** AI · **Depends on:** T027

**Modify:**
- `lib/ai/actions/create-ticket.ts` — if `parameters.description` is absent or fewer than 50 characters, make a second AI call using a lightweight prompt: `"Expand this into a structured bug/story description: {title}"` and use the result as `description`
- This second call bypasses the full JSON envelope — it uses a simple prose-generation prompt and takes the raw text response directly

**Done when:** `POST /api/v1/ai/prompt` with `"Create a bug: Login page crashes on mobile"` (no description) creates a ticket with a full Markdown description generated by the AI.

---

#### T045 — AI: Auto-suggest priority, labels, story points
**Phase:** 3 · **Layer:** AI · **Depends on:** T032

**Modify:**
- `components/ticket/TicketForm.tsx` — after the user types a title and description and blurs the description field, call a lightweight `POST /api/v1/ai/prompt` with intent `SUMMARIZE` and a special sub-prompt: `"Given this ticket title and description, suggest: priority (CRITICAL/HIGH/MEDIUM/LOW), relevant labels from this list: {labels}, story points (1-13). Respond in JSON: {priority, labels, storyPoints}"`
- Display suggestions as pills below the form fields with "Accept" buttons; clicking "Accept" fills the field

**Done when:** Creating a ticket with title "App crashes on login" auto-suggests CRITICAL priority and the "bug" label (if that label exists in the project).

---

#### T046 — AI: Dependency detection (related ticket suggestions)
**Phase:** 3 · **Layer:** AI · **Depends on:** T032

**Modify:**
- `lib/ai/actions/create-ticket.ts` — after creating the ticket, query the 5 most recently updated tickets in the same project; pass titles to the AI with a short prompt asking if any are related; if yes, return `related_suggestions: [{ ticketKey, reason }]` in the action result
- `components/ticket/TicketDetail.tsx` — on first render of a new ticket, if `related_suggestions` is present in the creation response, show a dismissable banner: "This looks related to WA-45 ('Auth token refresh fails'). Link them?"

**Done when:** Creating a ticket with a title similar to an existing one shows the suggestion banner on the ticket detail page.

---

#### T047 — AI: Sprint retrospective summary
**Phase:** 3 · **Layer:** AI · **Depends on:** T041

**Modify:**
- `app/api/v1/sprints/[sprintId]/close/route.ts` — after closing the sprint, trigger an async AI call: pass the sprint summary data (ticket counts, blocked items, velocity) to the AI and ask it to write a retrospective draft; store the result in `sprint.settings.retrospective`
- `components/sprint/SprintHeader.tsx` — after a sprint is closed, show a "View Retrospective" button that opens a modal displaying the AI-generated text (editable)

**Done when:** Closing a sprint via the UI results in a retrospective modal being available with AI-generated "what went well" and "what didn't" sections.

---

#### T048 — Comment threading UI
**Phase:** 3 · **Layer:** UI · **Depends on:** T032

**Modify:**
- `components/ticket/CommentThread.tsx` — upgrade from flat list to threaded view:
  - "Reply" button on each comment opens an inline reply textarea
  - Replies are indented under their parent
  - `@mention` autocomplete: when user types `@`, show a dropdown of project members; on selection, inserts `@Name` into the text and the backend stores the mention for notification purposes

**Done when:** A reply to a comment appears indented below it; typing `@Ravi` in a comment triggers the autocomplete dropdown.

---

#### T049 — Mobile-responsive UI pass
**Phase:** 3 · **Layer:** UI · **Depends on:** T028, T031, T032

**Modify:**
- `components/layout/Sidebar.tsx` — collapse to a hamburger menu on `md` breakpoint; slide-in drawer on mobile
- `components/board/KanbanBoard.tsx` — horizontal scroll on mobile; each column occupies full viewport width with swipe navigation
- `components/ticket/TicketDetail.tsx` — stacked single-column layout on mobile; sidebar fields move below the main content
- `components/layout/AIChatPanel.tsx` — full-screen sheet on mobile instead of side panel

**Done when:** The app is usable on a 390px viewport (iPhone SE) with no horizontal overflow and all interactive elements are reachable by thumb.

---

---

## Phase 4 — External Integrations (Stubs)

---

#### T050 — Outbound webhook stub (Slack / GitHub ready)
**Phase:** 4 · **Layer:** Lib · **Depends on:** T013

**Create:**
- `lib/integrations/webhook.ts` — `dispatchWebhook(event: string, payload: unknown): Promise<void>`
  - Reads `WEBHOOK_URL` env var; if not set, returns immediately (no-op)
  - If set, `POST` to the URL with `{ event, payload, timestamp, org_slug }`
  - Called at the end of `activityService.log()` in addition to Socket.io emit

**Modify:**
- `.env.example` — add `WEBHOOK_URL=` (empty default)

**Done when:** Setting `WEBHOOK_URL=https://webhook.site/...` in `.env` causes every ticket creation to POST to that URL; unset `WEBHOOK_URL` causes no HTTP calls.

---

#### T051 — README.md
**Phase:** 4 · **Layer:** Foundation · **Depends on:** T003, T005

**Create:**
- `README.md` covering:
  1. Prerequisites (Node 20, Docker + Docker Compose, Git)
  2. Quick start: `git clone` → `cp .env.example .env` → fill in `NEXTAUTH_SECRET` → `docker-compose up --build` → open `http://localhost:3000`
  3. Seeded login credentials
  4. Ollama setup: `brew install ollama` / download link → `ollama serve` → `ollama pull llama3`
  5. Switching to Claude API: set `AI_PROVIDER=claude` and `ANTHROPIC_API_KEY=` in `.env`; rebuild
  6. Running locally without Docker: `npm install` → `npx prisma migrate dev` → `npx prisma db seed` → `npm run dev`
  7. Running tests: `npm test`
  8. Project structure overview (link to `docs/architecture.md`)

**Done when:** A person who has never seen the repo can get the app running by following the README with no additional guidance.

---

#### T052 — Update CLAUDE.md
**Phase:** 4 · **Layer:** Foundation · **Depends on:** T051

**Modify:**
- `CLAUDE.md` — replace the placeholder content with the actual project details:
  - Install: `npm install`
  - Dev server: `npm run dev` (or `docker-compose up`)
  - DB migration: `npx prisma migrate dev`
  - Seed: `npx prisma db seed`
  - Build: `npm run build`
  - Lint: `npm run lint`
  - Tests: `npm test`
  - Architecture summary (one paragraph) with link to `docs/architecture.md`
  - AI provider switching instructions

**Done when:** `CLAUDE.md` accurately describes the current project commands and structure.

---

## Task Summary

| Phase | Tasks | Description |
|-------|-------|-------------|
| 1 — MVP | T001–T033 | Repo setup, auth, all API routes, AI Phase 1 actions, core UI screens |
| 2 — Sprints & Real-time | T034–T042 | Socket.io, drag-and-drop, sprint lifecycle, AI Phase 2 actions |
| 3 — Advanced AI + Polish | T043–T049 | Claude API, auto-suggest, dependency detection, retrospectives, mobile |
| 4 — Integrations | T050–T052 | Webhook stub, README, CLAUDE.md |
| **Total** | **52 tasks** | |

---

*End of tasks.md — TaskForge v1.0*
