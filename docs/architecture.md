# TaskForge — Architecture Document

**Version:** 1.0  
**Date:** 2026-05-06  
**Status:** Draft  
**Based on:** `docs/requirements.md` v1.0

---

## Table of Contents

1. [System Overview](#1-system-overview)
2. [Monorepo Folder Structure](#2-monorepo-folder-structure)
3. [Layer Architecture](#3-layer-architecture)
   - 3.1 [Frontend — Next.js App Router](#31-frontend--nextjs-app-router)
   - 3.2 [Backend — API Routes](#32-backend--api-routes)
   - 3.3 [AI Layer](#33-ai-layer)
   - 3.4 [Database Layer](#34-database-layer)
   - 3.5 [Real-time Layer — Socket.io](#35-real-time-layer--socketio)
   - 3.6 [Auth Layer — NextAuth.js](#36-auth-layer--nextauthjs)
   - 3.7 [File Storage](#37-file-storage)
4. [AI Request Lifecycle](#4-ai-request-lifecycle)
5. [Key Data Flows](#5-key-data-flows)
6. [Database Schema Architecture](#6-database-schema-architecture)
7. [Deployment Architecture](#7-deployment-architecture)
8. [Architectural Decisions](#8-architectural-decisions)

---

## 1. System Overview

### High-Level Component Diagram

```
┌─────────────────────────────────────────────────────────────────────┐
│                         Browser (Client)                            │
│                                                                     │
│  ┌──────────────┐  ┌──────────────┐  ┌──────────────────────────┐  │
│  │  Next.js     │  │  Kanban /    │  │  Global AI Chat Panel    │  │
│  │  App Router  │  │  Board UI    │  │  (Cmd+K overlay)         │  │
│  │  Pages &     │  │  shadcn/ui   │  │                          │  │
│  │  Layouts     │  │  components  │  │  → POST /api/v1/ai/prompt│  │
│  └──────┬───────┘  └──────┬───────┘  └──────────┬───────────────┘  │
│         │                 │                      │                  │
│         └─────────────────┴──────────────────────┘                  │
│                           │  HTTP + WebSocket                       │
└───────────────────────────┼─────────────────────────────────────────┘
                            │
┌───────────────────────────▼─────────────────────────────────────────┐
│                   Next.js Custom Server (server.ts)                 │
│                                                                     │
│  ┌─────────────────────────┐   ┌──────────────────────────────────┐ │
│  │   Next.js App Handler   │   │         Socket.io Server         │ │
│  │   (App Router + API     │   │   (attached to same HTTP server) │ │
│  │    Routes /api/v1/*)    │   │   Rooms: project:{key}           │ │
│  └────────────┬────────────┘   └──────────────────────────────────┘ │
│               │                                                     │
│  ┌────────────▼────────────────────────────────────────────────┐   │
│  │                    API Route Handlers                        │   │
│  │  /api/v1/projects  /api/v1/tickets  /api/v1/sprints         │   │
│  │  /api/v1/users     /api/v1/activity  /api/v1/ai/prompt      │   │
│  └────────────┬──────────────────────────────┬─────────────────┘   │
│               │                              │                      │
│  ┌────────────▼───────────┐   ┌─────────────▼──────────────────┐   │
│  │    Service Layer       │   │       AI Action Engine          │   │
│  │  lib/services/         │   │       lib/ai/                   │   │
│  │  ticket.service.ts     │   │  ┌──────────────────────────┐   │   │
│  │  sprint.service.ts     │   │  │  PromptParser             │   │   │
│  │  project.service.ts    │   │  │  IntentClassifier         │   │   │
│  │  notification.service  │   │  │  EntityExtractor          │   │   │
│  └────────────┬───────────┘   │  │  ActionExecutor           │   │   │
│               │               │  │  ConfirmationManager      │   │   │
│  ┌────────────▼───────────┐   │  └──────────┬───────────────┘   │   │
│  │    Prisma ORM          │   │             │                    │   │
│  │    lib/db/prisma.ts    │   │  ┌──────────▼───────────────┐   │   │
│  └────────────┬───────────┘   │  │  AI Provider Abstraction  │   │   │
│               │               │  │  lib/ai/provider.ts       │   │   │
└───────────────┼───────────────│──┴──────────┬───────────────────┘   │
                │               │             │                        │
┌───────────────▼───────┐       │   ┌─────────▼──────────────────┐   │
│   PostgreSQL           │       │   │  AI_PROVIDER=ollama (default│   │
│   (Docker container)  │       │   │  → http://localhost:11434   │   │
│                        │       │   │                            │   │
│   Tables:              │       │   │  AI_PROVIDER=claude        │   │
│   organizations        │       │   │  → Anthropic SDK           │   │
│   projects             │       │   └────────────────────────────┘   │
│   project_members      │       │                                    │
│   tickets              │       └────────────────────────────────────┘
│   sprints              │
│   users                │
│   comments             │
│   activity_logs        │
│   project_sequences    │
└────────────────────────┘
```

### Request Routing Summary

| Request Type | Entry Point | Handler |
|-------------|-------------|---------|
| Page navigation | `app/(routes)/` | Next.js Server Components |
| REST API call | `app/api/v1/` | Next.js Route Handlers |
| AI prompt | `POST /api/v1/ai/prompt` | AI Action Engine |
| WebSocket event | `server.ts` (Socket.io) | Socket.io event handlers |
| Auth | `app/api/auth/[...nextauth]/` | NextAuth.js |
| File upload | `POST /api/v1/tickets/:id/attachments` | Multer → local filesystem |

---

## 2. Monorepo Folder Structure

```
taskforge/
├── server.ts                      # Custom Node.js server (wraps Next.js + Socket.io)
├── next.config.ts                 # Next.js configuration (output: standalone)
├── docker-compose.yml             # PostgreSQL + app services
├── Dockerfile                     # Multi-stage build for Next.js app
├── .env.example                   # Template — committed to repo
├── .env                           # Local secrets — gitignored
├── .gitignore
├── README.md
│
├── prisma/
│   ├── schema.prisma              # Prisma schema (single source of truth for DB)
│   ├── seed.ts                    # Seed: 1 org, 5 users, 2 projects, 20+ tickets
│   └── migrations/                # Auto-generated migration files
│
├── ai/
│   └── system-prompt.txt          # AI system prompt template (human-editable)
│
├── app/                           # Next.js App Router root
│   ├── layout.tsx                 # Root layout (providers: Auth, Socket, Theme)
│   ├── page.tsx                   # Root redirect → /dashboard
│   │
│   ├── (auth)/                    # Auth route group (no sidebar layout)
│   │   ├── login/page.tsx
│   │   └── layout.tsx
│   │
│   ├── (app)/                     # Main app route group (with sidebar layout)
│   │   ├── layout.tsx             # Sidebar + top nav + AI chat panel overlay
│   │   ├── dashboard/page.tsx
│   │   ├── projects/
│   │   │   ├── page.tsx           # Project list
│   │   │   └── [key]/
│   │   │       ├── page.tsx       # Kanban board (default view)
│   │   │       ├── backlog/page.tsx
│   │   │       ├── planning/page.tsx
│   │   │       ├── reports/page.tsx
│   │   │       ├── settings/page.tsx
│   │   │       └── tickets/[ticketId]/page.tsx  # Ticket detail
│   │   ├── people/page.tsx
│   │   └── settings/page.tsx      # Org + user profile settings
│   │
│   └── api/
│       ├── auth/
│       │   └── [...nextauth]/route.ts
│       └── v1/
│           ├── projects/
│           │   ├── route.ts                         # GET list, POST create
│           │   └── [key]/
│           │       ├── route.ts                     # GET, PATCH, DELETE
│           │       ├── members/route.ts
│           │       ├── tickets/route.ts             # GET (filtered), POST create
│           │       └── sprints/route.ts             # GET list, POST create
│           ├── tickets/
│           │   └── [ticketId]/
│           │       ├── route.ts                     # GET, PATCH, DELETE
│           │       ├── comments/route.ts
│           │       ├── attachments/route.ts
│           │       └── activity/route.ts
│           ├── sprints/
│           │   └── [sprintId]/
│           │       ├── route.ts                     # GET, PATCH
│           │       ├── start/route.ts               # POST
│           │       ├── close/route.ts               # POST
│           │       └── summary/route.ts             # GET
│           ├── users/
│           │   ├── route.ts
│           │   └── [userId]/route.ts
│           ├── activity/route.ts
│           └── ai/
│               ├── prompt/route.ts                  # POST — main AI endpoint
│               └── session/route.ts                 # GET, DELETE
│
├── components/
│   ├── ui/                        # shadcn/ui primitives (Button, Card, Dialog…)
│   ├── layout/
│   │   ├── Sidebar.tsx
│   │   ├── TopNav.tsx
│   │   └── AIChatPanel.tsx        # Global AI overlay (Cmd+K)
│   ├── board/
│   │   ├── KanbanBoard.tsx
│   │   ├── KanbanColumn.tsx
│   │   └── TicketCard.tsx
│   ├── ticket/
│   │   ├── TicketDetail.tsx
│   │   ├── TicketForm.tsx
│   │   └── CommentThread.tsx
│   ├── sprint/
│   │   ├── SprintHeader.tsx
│   │   └── BacklogList.tsx
│   ├── reports/
│   │   ├── BurndownChart.tsx
│   │   └── VelocityChart.tsx
│   └── notifications/
│       └── NotificationBell.tsx
│
├── lib/
│   ├── db/
│   │   └── prisma.ts              # Prisma client singleton
│   ├── auth/
│   │   └── auth-options.ts        # NextAuth config (credentials provider)
│   ├── ai/
│   │   ├── provider.ts            # AI provider abstraction (routes to Ollama or Claude)
│   │   ├── ollama-provider.ts     # Ollama implementation
│   │   ├── claude-provider.ts     # Anthropic SDK implementation
│   │   ├── prompt-builder.ts      # Injects context into system-prompt.txt
│   │   ├── intent-parser.ts       # Parses JSON envelope from model response
│   │   ├── entity-resolver.ts     # Resolves names → IDs, dates → absolute, pronouns
│   │   ├── action-executor.ts     # Dispatches parsed action to service layer
│   │   └── actions/               # One file per executable action
│   │       ├── create-ticket.ts
│   │       ├── update-ticket.ts
│   │       ├── assign-ticket.ts
│   │       ├── transition-status.ts
│   │       ├── query-tickets.ts
│   │       ├── create-sprint.ts
│   │       ├── add-comment.ts
│   │       ├── get-sprint-summary.ts
│   │       ├── bulk-update-tickets.ts
│   │       └── create-project.ts
│   ├── services/
│   │   ├── ticket.service.ts
│   │   ├── sprint.service.ts
│   │   ├── project.service.ts
│   │   ├── user.service.ts
│   │   ├── comment.service.ts
│   │   ├── activity.service.ts    # Writes to ActivityLog; emits Socket.io events
│   │   └── notification.service.ts
│   ├── socket/
│   │   ├── server.ts              # Socket.io server setup + room management
│   │   └── client.ts              # Client-side socket hook (useSocket)
│   ├── permissions/
│   │   └── can.ts                 # Permission check: can(user, action, resource)
│   └── utils/
│       ├── date.ts                # Relative date → absolute (e.g. "next Friday")
│       ├── ticket-key.ts          # WA-42 generation via ProjectSequence table
│       └── sanitize.ts            # Input sanitization for AI prompts
│
├── hooks/
│   ├── useSocket.ts               # Subscribes to Socket.io room events
│   ├── useAIPrompt.ts             # Sends prompt, manages session context
│   └── useOptimisticTicket.ts     # Optimistic UI for drag-and-drop
│
└── types/
    ├── index.ts                   # Shared TypeScript types (mirrors Prisma models)
    └── ai.ts                      # AI envelope, intent, action types
```

---

## 3. Layer Architecture

### 3.1 Frontend — Next.js App Router

The frontend uses the Next.js 14 App Router with a mix of Server Components (data fetching, initial render) and Client Components (interactivity, real-time updates, AI chat).

#### Rendering Strategy

| Screen | Rendering | Reason |
|--------|-----------|--------|
| Dashboard | Server Component | Initial data fetched server-side; no real-time needed on load |
| Kanban Board | Client Component | Drag-and-drop, Socket.io subscription, optimistic updates |
| Backlog View | Client Component | Drag-and-drop between sprints |
| Ticket Detail | Split: shell = Server, comments = Client | SEO-safe detail, real-time comments |
| Reports | Server Component | Static charts from DB; no real-time |
| AI Chat Panel | Client Component | Full interactivity, session context management |
| Settings | Server Component | Form-based, no real-time |

#### Layout Hierarchy

```
app/layout.tsx                  (root: SessionProvider, SocketProvider, ThemeProvider)
└── app/(app)/layout.tsx        (Sidebar + TopNav + AIChatPanel overlay)
    ├── dashboard/page.tsx
    ├── projects/[key]/page.tsx (KanbanBoard — joins Socket.io room: project:{key})
    └── ...
```

The `AIChatPanel` component is rendered once at the `(app)` layout level, making it available on every screen. It is hidden by default and toggled via `Cmd/Ctrl + K` or the floating action button.

#### State Management

No external state manager (Redux, Zustand) is used in Phase 1. State lives in:
- **React Server Components** — for initial page data
- **React `useState` / `useReducer`** — for local component state
- **Custom hooks** (`useSocket`, `useAIPrompt`) — for shared cross-component state
- **URL search params** — for filter state on Kanban/Backlog views (shareable links)

---

### 3.2 Backend — API Routes

All API routes live under `app/api/v1/` and follow Next.js Route Handler conventions. Each handler:

1. Validates the JWT session via `getServerSession(authOptions)`.
2. Checks permissions via `can(session.user, action, resource)`.
3. Validates and sanitizes the request body.
4. Delegates to the relevant service function.
5. Emits a Socket.io event via `activityService.log(...)` (which triggers the broadcast).
6. Returns a typed JSON response.

#### Request Middleware Chain

```
Incoming Request
      │
      ▼
┌─────────────────────┐
│  getServerSession() │  ← Validates JWT from NextAuth cookie
│  → 401 if missing  │
└──────────┬──────────┘
           │
      ▼
┌─────────────────────┐
│  can(user, action,  │  ← Role-based permission check
│  resource)          │  ← 403 if denied
└──────────┬──────────┘
           │
      ▼
┌─────────────────────┐
│  Input validation   │  ← Zod schema validation on request body
│  + sanitization     │  ← 400 if invalid
└──────────┬──────────┘
           │
      ▼
┌─────────────────────┐
│  Service function   │  ← Business logic + Prisma query
└──────────┬──────────┘
           │
      ▼
┌─────────────────────┐
│  activityService    │  ← Writes ActivityLog + emits Socket.io event
│  .log(entry)        │
└──────────┬──────────┘
           │
      ▼
   JSON Response
```

#### Permission Check — `can()` utility

```typescript
// lib/permissions/can.ts
type Action = 'create' | 'read' | 'update' | 'delete' | 'assign' | 'bulk_update'
type Resource = 'ticket' | 'project' | 'sprint' | 'user' | 'comment'

function can(user: SessionUser, action: Action, resource: Resource, context?: {
  projectRole?: ProjectRole   // role within the specific project
  isOwner?: boolean
}): boolean
```

Permission is evaluated against both the org-level role (`user.role`) and the project-level role (`ProjectMember.role`), taking the more permissive of the two for project-scoped resources.

---

### 3.3 AI Layer

The AI layer is the most complex subsystem. It sits behind `POST /api/v1/ai/prompt` and consists of five sequential stages.

```
POST /api/v1/ai/prompt
         │
         ▼
┌─────────────────────────┐
│  1. PromptSanitizer     │  sanitize.ts — strips injection attempts
└──────────┬──────────────┘
           │
           ▼
┌─────────────────────────┐
│  2. ContextBuilder      │  prompt-builder.ts
│                         │  Loads ai/system-prompt.txt
│                         │  Injects: current_user, current_project,
│                         │  current_sprint, user_list, label_list,
│                         │  conversation_history (last 10 msgs)
└──────────┬──────────────┘
           │
           ▼
┌─────────────────────────┐
│  3. AI Provider         │  provider.ts
│                         │  Ollama: POST to localhost:11434/v1/chat
│                         │  Claude: Anthropic SDK tool_use
└──────────┬──────────────┘
           │  Raw model response
           ▼
┌─────────────────────────┐
│  4. IntentParser        │  intent-parser.ts
│                         │  Extracts JSON envelope from response
│                         │  Validates against Zod schema
│                         │  On malformed JSON: retry once with
│                         │  simplified prompt, then return CLARIFY
└──────────┬──────────────┘
           │  Parsed { intent, action, parameters, reply }
           ▼
┌─────────────────────────┐
│  5. ActionExecutor      │  action-executor.ts
│                         │  Checks: action !== null
│                         │  Checks: requires_confirmation → return
│                         │  confirmation_required in response
│                         │  Calls: can(user, action, resource)
│                         │  Dispatches to: lib/ai/actions/{action}.ts
│                         │  Each action calls service layer
│                         │  Writes ActivityLog with ai_triggered: true
└──────────┬──────────────┘
           │
           ▼
     Structured API Response
     { intent, action_taken, result, reply, clarification_needed,
       confirmation_required }
```

#### Provider Abstraction Interface

```typescript
// lib/ai/provider.ts
interface AIProvider {
  chat(
    systemPrompt: string,
    messages: ChatMessage[],
    tools?: ToolDefinition[]
  ): Promise<AIResponse>
}

interface AIResponse {
  rawContent: string
  toolCall?: { name: string; input: Record<string, unknown> }
}

// Runtime selection:
export function getProvider(): AIProvider {
  return process.env.AI_PROVIDER === 'claude'
    ? new ClaudeProvider()
    : new OllamaProvider()
}
```

#### Ollama vs Claude Response Handling

| Aspect | Ollama Path | Claude Path |
|--------|------------|-------------|
| Protocol | OpenAI-compatible `/v1/chat/completions` | Anthropic SDK `messages.create()` |
| Action extraction | Parse JSON envelope from `content` string | Read `tool_use` block directly |
| Fallback | Retry with simplified prompt on parse failure | Fall back to JSON envelope parse |
| Model | `llama3` or `mistral` (env: `OLLAMA_MODEL`) | `claude-sonnet-4-20250514` |
| Tool calling | Not used (unreliable) | Native `tool_use` blocks |

---

### 3.4 Database Layer

#### Prisma Client — Singleton Pattern

```typescript
// lib/db/prisma.ts
import { PrismaClient } from '@prisma/client'

const globalForPrisma = globalThis as unknown as { prisma: PrismaClient }

export const prisma =
  globalForPrisma.prisma ??
  new PrismaClient({ log: process.env.NODE_ENV === 'development' ? ['query'] : [] })

if (process.env.NODE_ENV !== 'production') globalForPrisma.prisma = prisma
```

The singleton prevents connection pool exhaustion in Next.js development mode (hot reload creates new module instances).

#### Prisma Middleware — Org Scoping

A Prisma middleware automatically injects `org_id` filters on all queries for multi-tenancy safety:

```typescript
prisma.$use(async (params, next) => {
  const ORG_SCOPED_MODELS = ['Project', 'Ticket', 'Sprint', 'User', 'ActivityLog']
  if (ORG_SCOPED_MODELS.includes(params.model) && params.action === 'findMany') {
    params.args.where = { ...params.args.where, org_id: currentOrgId() }
  }
  return next(params)
})
```

#### Ticket Key Generation — `ProjectSequence` Table

```
ProjectSequence {
  project_id   UUID    PK  FK → Project
  next_number  Int         default 1
}
```

On every `create_ticket`, a transaction atomically increments `next_number` and uses the returned value to construct the key (e.g., `WA-42`). This prevents gaps from failed inserts that would occur with `SERIAL`.

```typescript
const [sequence, ticket] = await prisma.$transaction([
  prisma.projectSequence.update({
    where: { project_id },
    data: { next_number: { increment: 1 } }
  }),
  prisma.ticket.create({ data: { ticket_number: sequence.next_number, ... } })
])
```

---

### 3.5 Real-time Layer — Socket.io

Socket.io is attached to the same HTTP server that serves Next.js, with no external broker.

#### Server Setup

```typescript
// server.ts
import { createServer } from 'http'
import next from 'next'
import { Server as SocketServer } from 'socket.io'

const app = next({ dev: process.env.NODE_ENV !== 'production' })
const handle = app.getRequestHandler()

app.prepare().then(() => {
  const httpServer = createServer((req, res) => handle(req, res))
  const io = new SocketServer(httpServer, { cors: { origin: '*' } })

  io.on('connection', (socket) => {
    socket.on('join:project', (projectKey: string) => {
      socket.join(`project:${projectKey}`)
    })
    socket.on('leave:project', (projectKey: string) => {
      socket.leave(`project:${projectKey}`)
    })
  })

  // Attach io to global so API routes can emit events
  ;(global as any).__io = io

  httpServer.listen(3000)
})
```

#### Event Emission Pattern

Events are emitted from `activityService.log()`, which is called at the end of every API handler. This centralises the broadcast logic — API routes do not call Socket.io directly.

```typescript
// lib/services/activity.service.ts
export async function log(entry: ActivityLogEntry) {
  await prisma.activityLog.create({ data: entry })

  const io: SocketServer = (global as any).__io
  if (io && entry.project_id) {
    const projectKey = await resolveProjectKey(entry.project_id)
    io.to(`project:${projectKey}`).emit(entry.action, {
      ticketId: entry.ticket_id,
      actorId: entry.actor_id,
      payload: entry.to_value,
      aiTriggered: entry.ai_triggered
    })
  }
}
```

#### Socket.io Room Structure

| Room | Joined by | Events received |
|------|-----------|----------------|
| `project:{key}` | Any user viewing that project | `ticket:created`, `ticket:updated`, `ticket:deleted`, `comment:added`, `sprint:started`, `sprint:closed` |
| `user:{userId}` | Authenticated user on connect | `notification:new` (personal notifications) |

#### Client-side Hook

```typescript
// hooks/useSocket.ts
export function useSocket(projectKey: string) {
  const socket = useContext(SocketContext)

  useEffect(() => {
    socket.emit('join:project', projectKey)
    return () => socket.emit('leave:project', projectKey)
  }, [projectKey])

  return socket
}
```

---

### 3.6 Auth Layer — NextAuth.js

NextAuth is configured with a single **Credentials provider** (email + password). OAuth is out of scope for Phase 1 but can be added as an additional provider without modifying the rest of the auth system.

#### Session Strategy

- **Strategy:** JWT (stateless sessions stored in a signed cookie)
- **Session payload:** `{ id, email, name, role, org_id }`
- **Cookie:** `HttpOnly`, `SameSite=Lax`, expires in 30 days

```typescript
// lib/auth/auth-options.ts
export const authOptions: NextAuthOptions = {
  providers: [
    CredentialsProvider({
      credentials: {
        email: { label: 'Email', type: 'email' },
        password: { label: 'Password', type: 'password' }
      },
      async authorize(credentials) {
        const user = await prisma.user.findUnique({ where: { email: credentials.email } })
        if (!user) return null
        const valid = await bcrypt.compare(credentials.password, user.password_hash)
        if (!valid) return null
        return { id: user.id, email: user.email, name: user.name, role: user.role, org_id: user.org_id }
      }
    })
  ],
  session: { strategy: 'jwt' },
  callbacks: {
    jwt({ token, user }) {
      if (user) { token.role = user.role; token.org_id = user.org_id }
      return token
    },
    session({ session, token }) {
      session.user.id = token.sub
      session.user.role = token.role
      session.user.org_id = token.org_id
      return session
    }
  }
}
```

All `/api/v1/*` routes call `getServerSession(authOptions)` at the top of the handler. A missing or invalid session returns a `401` response.

---

### 3.7 File Storage

Attachments are stored on the local filesystem. No cloud storage is used.

```
Storage path:   FILE_STORAGE_PATH env var  (default: ./public/uploads)
URL pattern:    /uploads/{ticketId}/{filename}
Max size:       20 MB (enforced server-side)
Allowed types:  image/*, application/pdf, text/plain, application/zip
```

Upload flow:
1. Client sends `multipart/form-data` to `POST /api/v1/tickets/:id/attachments`
2. Handler validates MIME type + size
3. File is written to `{FILE_STORAGE_PATH}/{ticketId}/{uuid}-{filename}`
4. Attachment metadata is saved to the `Ticket.attachments` JSON array

Files are served directly by Next.js from the `/public` directory. In the Docker setup, the uploads directory is bind-mounted from the host so files persist across container restarts.

---

## 4. AI Request Lifecycle

### Complete Sequence Diagram

```
User                  AIChatPanel           POST /api/v1/ai/prompt       AI Provider
  │                        │                          │                      │
  │  types prompt           │                          │                      │
  ├───────────────────────► │                          │                      │
  │                        │  POST { prompt,           │                      │
  │                        │    session_id, context } │                      │
  │                        ├─────────────────────────► │                      │
  │                        │                          │                      │
  │                        │                          │ sanitize prompt       │
  │                        │                          │ build system prompt   │
  │                        │                          │ inject context vars   │
  │                        │                          │                      │
  │                        │                          │ chat(system, msgs)   │
  │                        │                          ├─────────────────────► │
  │                        │                          │                      │
  │                        │                          │       raw response   │
  │                        │                          │ ◄────────────────────┤
  │                        │                          │                      │
  │                        │                          │ parse JSON envelope  │
  │                        │                          │ validate schema      │
  │                        │                          │                      │
  │                        │                 [if malformed JSON]             │
  │                        │                          │ retry with           │
  │                        │                          │ simplified prompt    │
  │                        │                          ├─────────────────────► │
  │                        │                          │ ◄────────────────────┤
  │                        │                          │                      │
  │                        │                 [if confirmation required]      │
  │                        │  { confirmation_required │                      │
  │                        │    reply: "I'm about to  │                      │
  │                        │    move 7 tickets..." }  │                      │
  │                        │ ◄────────────────────────┤                      │
  │  "Confirm? (yes/no)"   │                          │                      │
  │ ◄──────────────────────┤                          │                      │
  │  "yes"                 │                          │                      │
  ├───────────────────────► │                          │                      │
  │                        │  POST { prompt: "yes",   │                      │
  │                        │    pending_action: {...} }│                      │
  │                        ├─────────────────────────► │                      │
  │                        │                          │                      │
  │                        │                 [if action ready]               │
  │                        │                          │ can(user, action)    │
  │                        │                          │ → 403 if denied      │
  │                        │                          │                      │
  │                        │                          │ dispatch to          │
  │                        │                          │ action handler       │
  │                        │                          │ (e.g. create_ticket) │
  │                        │                          │                      │
  │                        │                          │ call service layer   │
  │                        │                          │ → Prisma write       │
  │                        │                          │ → ActivityLog write  │
  │                        │                          │ → Socket.io emit     │
  │                        │                          │   ─────────────────► │ (Kanban updates)
  │                        │                          │                      │
  │                        │  { action_taken,         │                      │
  │                        │    result: { ticket_id } │                      │
  │                        │    reply: "Created WA-47"│                      │
  │                        │ ◄────────────────────────┤                      │
  │  "Created WA-47..."    │                          │                      │
  │ ◄──────────────────────┤                          │                      │
  │  (ticket link rendered)│                          │                      │
```

### Session Context Object (Client-managed)

The client sends this with every request. The server never stores session context between requests in Phase 1.

```typescript
interface AISessionContext {
  session_id: string                    // UUID, generated client-side on first message
  conversation_history: ChatMessage[]   // Last 10 messages (user + assistant)
  current_project_key: string | null    // From URL or last project visited
  current_sprint_id: string | null      // Active sprint of current project
  last_created_entity: {               // Set by client after each CREATE response
    type: 'ticket' | 'sprint' | 'project'
    id: string
    key: string
  } | null
}
```

---

## 5. Key Data Flows

### 5.1 Ticket Creation via UI

```
User fills TicketForm → POST /api/v1/projects/{key}/tickets
  → validate session
  → check can(user, 'create', 'ticket')
  → generate ticket_number via ProjectSequence transaction
  → prisma.ticket.create(...)
  → activityService.log({ action: 'ticket.created', ... })
    → prisma.activityLog.create(...)
    → io.to('project:WA').emit('ticket:created', { ticketId, ... })
  → return 201 { ticket }

Client receives 201
  → optimistic update already applied
  → OR: Socket.io event updates Kanban board in real-time for other users
```

### 5.2 Ticket Status Change via Drag-and-Drop

```
User drags ticket card to new column
  → useOptimisticTicket: update local state immediately (no flicker)
  → PATCH /api/v1/tickets/{ticketId} { status: 'IN_REVIEW' }
  → service: prisma.ticket.update(...)
  → activityService.log({ action: 'ticket.status.changed', from: 'TODO', to: 'IN_REVIEW' })
    → io.to('project:WA').emit('ticket:updated', { ticketId, status: 'IN_REVIEW' })
  → All other users viewing the same board see card move in real-time
  → If drag failed: revert optimistic update from error response
```

### 5.3 Sprint Close Flow

```
PM clicks "Close Sprint" on SprintHeader
  → Confirmation dialog shown: "3 incomplete tickets will move to backlog"
  → POST /api/v1/sprints/{sprintId}/close
  → check can(user, 'update', 'sprint')
  → transaction:
      prisma.sprint.update({ status: 'COMPLETED' })
      prisma.ticket.updateMany({  ← move incomplete tickets to backlog
        where: { sprint_id, status: { notIn: ['DONE', 'CANCELLED'] } },
        data: { sprint_id: null }
      })
  → activityService.log({ action: 'sprint.closed', ... })
  → io.to('project:WA').emit('sprint:closed', { sprintId, movedTickets: 3 })
  → return 200 { sprint, movedTickets }
```

### 5.4 AI Bulk Action Flow

```
User types: "Move all Amit's tickets in the current sprint to In Review"
  → POST /api/v1/ai/prompt { prompt, context: { current_sprint_id } }
  → sanitize → build system prompt → call AI provider
  → parse JSON: { intent: BULK_ACTION, action: bulk_update_tickets,
      parameters: { filter: { assignee: Amit, sprint_id }, update: { status: IN_REVIEW } } }
  → action: bulk_update_tickets
  → entity-resolver: resolve "Amit" → user_id, "current sprint" → sprint_id
  → query: prisma.ticket.findMany(filter) → count = 5
  → requires_confirmation: true
  → return { confirmation_required: true,
      reply: "I'm about to move 5 tickets assigned to Amit to In Review. Confirm?" }

User replies: "yes"
  → POST /api/v1/ai/prompt { prompt: "yes", pending_action: { ... } }
  → can(user, 'bulk_update', 'ticket') → permitted
  → prisma.ticket.updateMany({ where: filter, data: { status: 'IN_REVIEW' } })
  → for each ticket: activityService.log({ ai_triggered: true, ai_prompt: original_prompt, ... })
  → io.to('project:WA').emit('ticket:updated', ...) × 5
  → return { action_taken: 'bulk_update_tickets', result: { updated: 5 },
      reply: "Done — moved 5 tickets to In Review." }
```

---

## 6. Database Schema Architecture

### Entity Relationship Diagram

```
Organization ──< User
     │
     └──< Project ──< ProjectMember >── User
              │
              ├──< Sprint
              │
              └──< Ticket ──< Ticket (self-ref: sub-tasks, parent_id)
                    │              └── Ticket (self-ref: epic_id)
                    ├──< Comment ──< Comment (self-ref: threading, parent_id)
                    └──< ActivityLog

ActivityLog ──── User (actor)
ActivityLog ──── Project (optional)
ActivityLog ──── Ticket (optional)
ActivityLog ──── Sprint (optional)

ProjectSequence ── Project (1:1, tracks next ticket number per project)
```

### Index Strategy

Performance-critical queries and their required indexes:

| Query | Index |
|-------|-------|
| Kanban board load: tickets by project + sprint | `(project_id, sprint_id)` |
| Backlog: tickets by project, no sprint | `(project_id, sprint_id)` (null sprint) |
| My tickets: tickets by assignee + status | `(assignee_id, status)` |
| AI query: tickets by type + status + created_at | `(project_id, type, status, created_at)` |
| Activity log: by ticket | `(ticket_id, timestamp)` |
| Activity log: AI audit trail | `(ai_triggered, timestamp)` |
| Notification lookup | `(user_id, read, created_at)` |

---

## 7. Deployment Architecture

### Docker Compose Stack

```
docker-compose up
       │
       ├── postgres (port 5432)
       │     postgres:15 image
       │     Volume: postgres_data (persistent)
       │     Healthcheck: pg_isready
       │
       └── app (port 3000)
             Dockerfile (multi-stage build)
             depends_on: postgres (health condition)
             Environment:
               DATABASE_URL → postgres container
               AI_PROVIDER=ollama
               OLLAMA_BASE_URL=http://host.docker.internal:11434
             Volume: ./public/uploads → /app/public/uploads (bind mount)
             Entrypoint: node server.js (compiled custom server)
```

### Dockerfile Strategy (Multi-stage)

```dockerfile
# Stage 1: deps
FROM node:20-alpine AS deps
WORKDIR /app
COPY package.json package-lock.json ./
RUN npm ci

# Stage 2: builder
FROM node:20-alpine AS builder
WORKDIR /app
COPY --from=deps /app/node_modules ./node_modules
COPY . .
RUN npx prisma generate
RUN npm run build

# Stage 3: runner
FROM node:20-alpine AS runner
WORKDIR /app
ENV NODE_ENV production
COPY --from=builder /app/.next/standalone ./
COPY --from=builder /app/.next/static ./.next/static
COPY --from=builder /app/public ./public
COPY --from=builder /app/ai ./ai          # system-prompt.txt
COPY --from=builder /app/server.js ./     # compiled custom server
EXPOSE 3000
CMD ["node", "server.js"]
```

### Startup Sequence

```
docker-compose up
  1. PostgreSQL container starts, healthcheck passes
  2. App container starts
  3. Prisma runs migrations: npx prisma migrate deploy
  4. Seed script runs if DB is empty: npx prisma db seed
  5. Next.js custom server starts on port 3000
  6. Socket.io attaches to same HTTP server
  7. App is accessible at http://localhost:3000
```

Migration and seed are run via the Docker entrypoint script (`entrypoint.sh`), not at build time, so the database is always up before migrations run.

### Ollama Integration (Host Machine)

Ollama runs on the host machine (not in Docker), accessible from the container via `host.docker.internal:11434`. This is the standard pattern for local AI inference — running the model inside Docker would require GPU passthrough configuration that is not portable.

```
Host Machine
  ├── Ollama (port 11434)          ← pull llama3 or mistral once
  │     ollama serve
  │     ollama pull llama3
  │
  └── Docker
        ├── postgres:5432
        └── app:3000
              └── AI calls → http://host.docker.internal:11434
```

---

## 8. Architectural Decisions

Each decision below maps to an open question from `requirements.md` §12.

### AD-1: Ollama JSON Fallback Strategy

**Decision:** Retry once with a simplified prompt on malformed JSON, then return `CLARIFY` intent if the second attempt also fails. Additionally, validate all AI responses against a strict Zod schema before dispatching to the action executor.

**Rationale:** A single silent retry handles transient model inconsistency without user-visible friction. The Zod validation surface means malformed responses are caught deterministically, not silently swallowed. Option B (always confirm for Ollama) was rejected because it would add a round-trip to every clear, unambiguous prompt.

**Implementation:** `intent-parser.ts` — catches `ZodError`, retries with a reduced system prompt that emphasises the JSON format requirement, then falls back to `{ intent: 'CLARIFY', action: null, reply: "I didn't quite understand that — could you rephrase?" }`.

---

### AD-2: Multi-Tenancy via Prisma Middleware (Phase 1)

**Decision:** Implement org scoping at the application layer via Prisma middleware that injects `org_id` on all queries. Row-level security (Postgres RLS) is deferred to Phase 4.

**Rationale:** For a single-org local deployment, RLS adds schema complexity with no benefit. The Prisma middleware approach is simple, testable, and can be replaced by RLS later without changing service layer code.

**Risk:** If the middleware is bypassed (e.g., a raw SQL query), data isolation breaks. Mitigation: ban `prisma.$queryRaw` in project linting rules except in migrations.

---

### AD-3: Custom Node.js Server for Socket.io

**Decision:** Use a custom `server.ts` that wraps the Next.js request handler and attaches Socket.io to the same HTTP server. This locks the application to Node.js runtime mode.

**Rationale:** Next.js App Router's Edge Runtime does not support persistent WebSocket connections. The custom server pattern is the standard solution for Socket.io + Next.js. The local Docker deployment target has no need for Edge/Vercel compatibility.

**Consequence:** `next.config.ts` must set `output: 'standalone'` and `runtime` must not be set to `'edge'` on any route that uses Socket.io. The app cannot be deployed to Vercel without replacing Socket.io with a managed WebSocket service.

---

### AD-4: Client-managed AI Session Context (Phase 1)

**Decision:** The client sends the full conversation history (last 10 messages) and context object with every request. The server treats each request as stateless with respect to AI session.

**Rationale:** Matches the standard LLM chat UX pattern, requires no server-side session storage, and simplifies horizontal scaling. The 10-message cap controls token usage with both Ollama and Claude.

**Trade-off:** Conversation context is lost on browser refresh. Acceptable for Phase 1. Phase 3 can introduce an `ai_sessions` database table to persist history if cross-device continuity is needed.

---

### AD-5: Ticket Key Generation via `ProjectSequence` Table

**Decision:** Use a dedicated `ProjectSequence` table with an atomic increment transaction rather than database `SERIAL` sequences.

**Rationale:** `SERIAL` / `SEQUENCE` in Postgres does not roll back on transaction failure, creating gaps (e.g., WA-41, WA-43 — no WA-42). While gaps are acceptable in most systems, ticket keys in a PM tool are user-visible identifiers that users reference in conversation and code comments. Gaps cause confusion. The `ProjectSequence` approach guarantees sequential, gap-free keys at the cost of a small additional write per ticket creation.

---

*End of architecture.md — TaskForge v1.0*
