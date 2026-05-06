# TaskForge — Product Requirements Document

**Version:** 1.0  
**Date:** 2026-05-06  
**Status:** Draft

---

## Table of Contents

1. [Executive Summary](#1-executive-summary)
2. [User Roles & Permissions](#2-user-roles--permissions)
3. [Core Entities / Data Models](#3-core-entities--data-models)
4. [AI Assistant — Core Feature](#4-ai-assistant--core-feature)
5. [Traditional UI Screens](#5-traditional-ui-screens)
6. [Notifications & Real-time Updates](#6-notifications--real-time-updates)
7. [Integrations](#7-integrations)
8. [Tech Stack](#8-tech-stack)
9. [API Design](#9-api-design)
10. [Non-Functional Requirements](#10-non-functional-requirements)
11. [Phased Rollout Plan](#11-phased-rollout-plan)
12. [Open Questions / Decisions Needed](#12-open-questions--decisions-needed)

---

## 1. Executive Summary

### Product Vision

TaskForge is an AI-first project management application built for software development teams. It provides all the organizational capabilities of tools like Jira — ticket tracking, sprint management, Kanban boards, reporting — while fundamentally reimagining the primary interaction model: instead of navigating menus and forms, users accomplish most actions through a natural language AI assistant embedded throughout the product.

### Target Users

- **Small to mid-size engineering teams** (2–50 people) who find enterprise PM tools like Jira too heavyweight and form-heavy.
- **Individual developers** running personal projects who want structure without friction.
- **Engineering managers and project managers** who need fast access to status, blockers, and summaries without drilling through nested UI.
- **Teams adopting AI tooling** and wanting to understand how conversational interfaces can replace traditional CRUD interfaces.

### Core Value Proposition

| Jira | TaskForge |
|------|-----------|
| Navigate menus to create a ticket | Type: *"Create a bug for the login crash, assign Ravi, High priority, due Friday"* |
| Click through filters to find tickets | Ask: *"Show me all open bugs created this week in Project Beta"* |
| Manually compile sprint status | Ask: *"Summarize the current sprint — what's blocked and what's done?"* |
| Update tickets one at a time | Say: *"Move all Amit's tickets in this sprint to In Review"* |

### Key Differentiator

Every action available through the UI is also available through a natural language prompt. The AI understands context (who you are, what project you're in, what sprint is active), resolves ambiguous references ("it", "me", "current sprint"), and handles multi-step operations from a single prompt. The traditional UI — boards, lists, forms — still exists for visualization, overview, and discovery, but it is the secondary interface, not the primary one.

---

## 2. User Roles & Permissions

### Role Definitions

| Role | Description |
|------|-------------|
| **Admin** | Full control over the organization: manages users, projects, billing settings, and can perform any action. |
| **Project Manager** | Creates and manages projects, sprints, and team assignments. Can perform all ticket operations. |
| **Developer** | Creates, updates, and transitions tickets they are assigned to or within projects they are members of. |
| **Viewer** | Read-only access to projects and tickets. Cannot create, update, or delete anything. |

### Permissions Matrix

| Action | Admin | Project Manager | Developer | Viewer |
|--------|-------|-----------------|-----------|--------|
| Create organization | ✅ | ❌ | ❌ | ❌ |
| Manage org users | ✅ | ❌ | ❌ | ❌ |
| Create project | ✅ | ✅ | ❌ | ❌ |
| Delete project | ✅ | ✅ (own) | ❌ | ❌ |
| Manage project members | ✅ | ✅ | ❌ | ❌ |
| Create ticket | ✅ | ✅ | ✅ | ❌ |
| Update any ticket | ✅ | ✅ | ✅ (own project) | ❌ |
| Delete ticket | ✅ | ✅ | ❌ | ❌ |
| Assign ticket to others | ✅ | ✅ | ✅ (own project) | ❌ |
| Create/close sprint | ✅ | ✅ | ❌ | ❌ |
| Add comment | ✅ | ✅ | ✅ | ❌ |
| View tickets | ✅ | ✅ | ✅ | ✅ |
| View reports | ✅ | ✅ | ✅ | ✅ |
| Bulk update via AI | ✅ | ✅ | ✅ (within role limits) | ❌ |

### AI Prompt Permissions

The AI assistant enforces the same permission boundaries as the UI. A Viewer who types "create a ticket" will receive a response explaining they do not have permission. A Developer cannot delete tickets even via AI. All AI-executed actions are checked against the current user's role before execution — the AI layer is **not** a permission bypass vector.

---

## 3. Core Entities / Data Models

### 3.1 Organization

```
Organization {
  id              UUID          PK
  name            String        unique
  slug            String        unique (URL-safe identifier)
  created_at      DateTime
  updated_at      DateTime
  owner_id        UUID          FK → User
  settings        JSON          (theme, default project settings)
}
```

Multi-tenancy is implemented at the organization level. All data (projects, tickets, users) is scoped to an organization. In the local version, a single organization is assumed, but the schema supports multiple.

---

### 3.2 Project

```
Project {
  id              UUID          PK
  org_id          UUID          FK → Organization
  key             String        unique per org (e.g., "WA", "MB") — used as ticket prefix
  name            String
  description     String?
  type            Enum          [SCRUM, KANBAN]
  status          Enum          [ACTIVE, ARCHIVED]
  created_at      DateTime
  updated_at      DateTime
  created_by      UUID          FK → User
  settings        JSON          (column config, workflow config, default assignee)
}

ProjectMember {
  id              UUID          PK
  project_id      UUID          FK → Project
  user_id         UUID          FK → User
  role            Enum          [ADMIN, PROJECT_MANAGER, DEVELOPER, VIEWER]
  joined_at       DateTime
}
```

---

### 3.3 Ticket / Issue

```
Ticket {
  id              UUID          PK
  ticket_number   Int           auto-increment per project (e.g., WA-42)
  project_id      UUID          FK → Project
  sprint_id       UUID?         FK → Sprint (null = backlog)
  parent_id       UUID?         FK → Ticket (for sub-tasks)
  epic_id         UUID?         FK → Ticket where type = EPIC

  title           String
  description     String?       (Markdown)
  type            Enum          [EPIC, STORY, TASK, BUG, SUBTASK]
  status          Enum          [BACKLOG, TODO, IN_PROGRESS, IN_REVIEW, DONE, CANCELLED]
  priority        Enum          [CRITICAL, HIGH, MEDIUM, LOW]
  story_points    Int?
  due_date        DateTime?

  assignee_id     UUID?         FK → User
  reporter_id     UUID          FK → User

  labels          String[]
  attachments     JSON[]        [{name, path, size, uploaded_at, uploaded_by}]

  created_at      DateTime
  updated_at      DateTime
}
```

---

### 3.4 Sprint

```
Sprint {
  id              UUID          PK
  project_id      UUID          FK → Project
  name            String        (e.g., "Sprint 4")
  goal            String?
  start_date      DateTime
  end_date        DateTime
  status          Enum          [PLANNED, ACTIVE, COMPLETED]
  created_at      DateTime
  updated_at      DateTime
  created_by      UUID          FK → User
}
```

---

### 3.5 User

```
User {
  id              UUID          PK
  org_id          UUID          FK → Organization
  email           String        unique
  name            String
  avatar_url      String?       (local filesystem path)
  password_hash   String        (bcrypt)
  role            Enum          [ADMIN, PROJECT_MANAGER, DEVELOPER, VIEWER]  (org-level default)
  timezone        String        default "UTC"
  created_at      DateTime
  updated_at      DateTime
  last_active_at  DateTime?

  notification_preferences JSON {
    email_on_assign:    Boolean
    email_on_mention:   Boolean
    in_app_on_assign:   Boolean
    in_app_on_mention:  Boolean
    in_app_on_ai_action: Boolean
  }
}
```

---

### 3.6 Comment

```
Comment {
  id              UUID          PK
  ticket_id       UUID          FK → Ticket
  parent_id       UUID?         FK → Comment (for threading)
  author_id       UUID          FK → User
  body            String        (Markdown, supports @mentions)
  reactions       JSON[]        [{emoji, user_ids[]}]
  created_at      DateTime
  updated_at      DateTime
  edited          Boolean       default false
}
```

---

### 3.7 Activity Log

```
ActivityLog {
  id              UUID          PK
  org_id          UUID          FK → Organization
  project_id      UUID?         FK → Project
  ticket_id       UUID?         FK → Ticket
  sprint_id       UUID?         FK → Sprint
  actor_id        UUID          FK → User (or system)
  action          String        (e.g., "ticket.created", "ticket.status.changed")
  from_value      JSON?
  to_value        JSON?
  timestamp       DateTime

  ai_triggered    Boolean       default false
  ai_prompt       String?       (original user prompt, if AI-triggered)
  ai_intent       String?       (classified intent, e.g., "TRANSITION")
  ai_action       String?       (executed action function name)
}
```

Every change — whether made via UI or AI — writes to this log. AI-triggered entries include the original prompt, parsed intent, and executed action for full auditability.

---

## 4. AI Assistant — Core Feature

### 4a. Natural Language Action Engine

#### Overview

The AI action engine accepts a free-text prompt from the user, classifies the intent, extracts relevant entities, maps to a system action, confirms if needed, and executes. The engine is stateless between sessions but maintains context within a session (conversation history is passed with each request).

#### Intent Classification

| Intent | Description | Examples |
|--------|-------------|----------|
| `CREATE` | Create a new entity | Create ticket, project, sprint, comment |
| `UPDATE` | Modify an existing entity's fields | Change title, description, priority, due date |
| `DELETE` | Remove an entity | Delete ticket, close sprint |
| `QUERY` | Read/search/filter data | Show tickets, find bugs, list my tasks |
| `SUMMARIZE` | Generate a summary or report | Sprint summary, what's blocked, velocity report |
| `ASSIGN` | Change ticket assignee | Assign ticket to user, unassign |
| `TRANSITION` | Change ticket status | Move to In Review, mark as Done |
| `BULK_ACTION` | Apply an action to multiple entities | Move all Amit's tickets, close all Done tickets |
| `COMMENT` | Add a comment to a ticket | Add comment saying X on ticket Y |

#### Entity Extraction

From a user prompt, the engine extracts:

| Entity | Examples |
|--------|---------|
| Project | "Project Alpha", "Mobile App", "this project" (uses current context) |
| Ticket ID | "WA-123", "that ticket", "the one I just created" |
| Assignee | "Ravi", "me", "Priya" — resolved to User IDs via name matching |
| Priority | "High", "Critical", "high priority" |
| Ticket Type | "bug", "story", "task", "epic" |
| Status | "In Review", "Done", "In Progress" |
| Sprint | "Sprint 4", "current sprint", "next sprint" |
| Due Date | "next Friday", "end of sprint", "May 15" — resolved to absolute dates |
| Description | Free text after structural entities are extracted |
| Labels | "backend", "frontend", "auth" — matched against existing label list |

#### Ambiguity Handling

When the engine cannot resolve an entity with confidence, it asks a single targeted clarifying question rather than proceeding with a guess:

- Ambiguous assignee: *"I found two users named Ravi — did you mean Ravi Shankar or Ravi Patel?"*
- Missing required field: *"Which project should I create this ticket in?"*
- Ambiguous ticket reference: *"Did you mean ticket WA-42 ('Login crash') or WA-47 ('Auth page error')?"*

The clarification response is returned in the same JSON envelope (see §4f), with `"action": null` and a `"clarification_needed"` field.

#### Confirmation Flow

Destructive or bulk actions always present a confirmation step before executing:

- **Bulk actions:** *"I'm about to move 7 tickets from Amit to In Review. Confirm? (yes/no)"*
- **Deletions:** *"This will permanently delete ticket WA-45. Are you sure?"*
- **Project deletion:** Requires typing the project name explicitly, even via AI.
- **Sprint close:** *"Closing Sprint 4 will move 3 incomplete tickets to the backlog. Proceed?"*

Confirmation state is tracked within the session context. The user replies "yes" and the action executes. Replying "no" cancels with a message.

#### Multi-Step Actions from a Single Prompt

The engine decomposes compound prompts into ordered sub-actions:

**Input:** *"Create a bug, assign it to Priya, set priority to High, and add it to the current sprint"*

**Decomposed:**
1. `create_ticket` — type: BUG, description: [extracted]
2. `assign_ticket` — assignee: Priya [resolved to user_id]
3. `update_ticket` — priority: HIGH
4. `update_ticket` — sprint_id: [current active sprint]

Each sub-action is executed in sequence. If one fails, subsequent steps are skipped and the user is informed of partial completion.

---

### 4b. Prompt Examples & Spec Coverage

#### "Create a ticket in Project Alpha for fixing the login page crash, assign to Ravi, mark as Bug, High priority, due next Friday"

```json
{
  "intent": "CREATE",
  "action": "create_ticket",
  "parameters": {
    "project_key": "ALPHA",
    "title": "Fix login page crash",
    "type": "BUG",
    "priority": "HIGH",
    "assignee": "ravi@example.com",
    "due_date": "2026-05-15"
  },
  "reply": "Created ticket ALPHA-23 'Fix login page crash' — assigned to Ravi, Bug, High priority, due May 15."
}
```

#### "Move all tickets assigned to Amit in the current sprint to 'In Review'"

- Intent: `BULK_ACTION` → `transition_status`
- Confirms count before executing
- Filters: `sprint_id = active_sprint`, `assignee = amit`, applies `status = IN_REVIEW`

#### "Show me all open bugs in Project Beta created this week"

- Intent: `QUERY` → `query_tickets`
- Filters: `project = Beta`, `type = BUG`, `status != DONE`, `created_at >= start_of_week`
- Returns formatted list in reply

#### "Summarize the current sprint — what's blocked, what's done, what's in progress"

- Intent: `SUMMARIZE` → `get_sprint_summary`
- Groups tickets by status, highlights blockers (tickets with CRITICAL priority or flagged as blocked), returns structured summary

#### "Create a new project called 'Mobile App' with Scrum template and add Priya, Ravi, and Amit as developers"

- Intent: `CREATE` → `create_project`, then `add_project_members` (bulk)
- Requires Project Manager or Admin role

#### "Assign all unassigned tickets in the backlog to Neha"

- Intent: `BULK_ACTION` → `bulk_update_tickets`
- Confirms count: *"4 backlog tickets are unassigned. Assign all to Neha?"*

#### "What is Ravi working on right now?"

- Intent: `QUERY` → `query_tickets`
- Filters: `assignee = Ravi`, `status IN [IN_PROGRESS, IN_REVIEW]`, `sprint = active_sprint`

#### "Close all tickets with status Done in Sprint 3"

- Intent: `BULK_ACTION` → `bulk_update_tickets`
- Updates `status = CANCELLED` (or `DONE`) — requires PM or Admin role
- Confirmation required

#### "Add a comment on ticket WA-123 saying the fix has been deployed to staging"

- Intent: `COMMENT` → `add_comment`
- Parameters: `ticket_id = WA-123`, `body = "The fix has been deployed to staging."`

#### "Generate a sprint report for Sprint 4 of Project Alpha"

- Intent: `SUMMARIZE` → `get_sprint_summary`
- Returns: total tickets, completed, carried over, velocity (story points), top contributors

---

### 4c. Context Awareness

The AI maintains the following context within a session:

| Context Variable | How It's Set | How It's Used |
|-----------------|-------------|--------------|
| `current_user` | Auth session | Resolves "me", "my", "assign to me" |
| `current_project` | Last project navigated to in UI | Resolves "this project", "current backlog" |
| `current_sprint` | Active sprint of current project | Resolves "current sprint", "this sprint" |
| `last_created_entity` | Set after each CREATE action | Resolves "that ticket", "it", "add to it" |
| `conversation_history` | Rolling last 10 messages | Enables: "now add a subtask to that ticket" |

**Pronoun Resolution Examples:**
- *"assign it to me"* → ticket from `last_created_entity`, user from `current_user`
- *"what's in the current sprint"* → sprint from `current_sprint`
- *"now add a subtask to that ticket"* → parent from `last_created_entity`

Session context is stored server-side per authenticated user session and cleared on logout.

---

### 4d. AI Limitations & Guardrails

| Scenario | Behavior |
|----------|----------|
| Delete entire project | Requires explicit 3-step confirmation: classify intent → warn → require project name input |
| Low-confidence parse (< 70%) | Returns what it understood and asks: *"I think you want to create a bug. Is that right?"* |
| Action outside user's permissions | Returns: *"You don't have permission to delete tickets. Ask a Project Manager."* |
| Prompt that references non-existent entity | Returns: *"I couldn't find a project called 'Omega'. Did you mean 'Omni'?"* |
| Ambiguous bulk action scope | Always confirms affected count before executing |
| Prompt injection attempts | Input is sanitized server-side before being passed to the model; model is instructed to refuse system-level instructions from user messages |
| AI generates harmful content | Model is instructed to stay within the task management domain; off-topic requests receive a polite refusal |

All AI actions — including refused actions — are logged in the Activity Log with `ai_triggered: true` and the original prompt.

---

### 4e. AI-Generated Content

#### Auto-Generated Ticket Descriptions

When a user provides a brief title or one-liner, the AI can expand it into a structured description:

**Input:** *"Ticket: Fix cart total calculation on checkout"*

**AI-generated description:**
```
## Summary
The cart total is not calculating correctly at the checkout step.

## Steps to Reproduce
1. Add multiple items to the cart
2. Navigate to checkout
3. Observe total amount displayed

## Expected Behaviour
Total should correctly sum all item prices including applicable taxes.

## Actual Behaviour
[To be filled in by reporter]

## Priority Justification
Directly impacts purchase completion — high revenue risk.
```

#### Auto-Suggested Fields

After a ticket title + description are provided, the AI suggests:
- **Priority:** Inferred from keywords ("crash", "data loss" → CRITICAL; "typo", "minor" → LOW)
- **Labels:** Matched against existing project labels based on description content
- **Story Points:** Suggested based on description length and keyword complexity indicators

Suggestions are shown as a preview and require user confirmation before being applied.

#### Sprint Retrospective Summary

At sprint close, the AI can generate a retrospective draft:
- What went well (tickets completed on time, high velocity)
- What didn't (blocked tickets, overdue items, unfinished stories)
- Action items (suggested based on recurring blocker patterns)

#### Dependency Detection

When creating or viewing a ticket, the AI scans existing tickets and suggests:
*"This looks related to WA-45 ('Auth token refresh fails'). Would you like to link them?"*

Matching is based on title similarity and shared labels.

---

### 4f. AI Implementation Architecture

#### JSON Response Envelope

The AI model is instructed (via system prompt) to always respond in a structured JSON envelope. This approach works with both Ollama (which does not reliably support native tool/function calling) and Claude API (which uses native tool calling for higher accuracy).

```json
{
  "intent": "CREATE | UPDATE | DELETE | QUERY | SUMMARIZE | ASSIGN | TRANSITION | BULK_ACTION | COMMENT | CLARIFY | REFUSE",
  "action": "create_ticket | update_ticket | assign_ticket | transition_status | query_tickets | create_sprint | add_comment | get_sprint_summary | bulk_update_tickets | create_project | null",
  "parameters": {
    "field": "value"
  },
  "clarification_needed": null,
  "reply": "Human-readable response shown to the user."
}
```

When `action` is `null`, the `clarification_needed` field contains a question for the user. The `reply` field is always present and shown directly to the user in the chat panel.

#### System Prompt Template

The system prompt is stored in `ai/system-prompt.txt` and loaded at runtime. This file is designed to be human-readable and easily editable for experimentation without touching application code. It instructs the model on:

- The JSON envelope format (required for every response)
- Available actions and their parameter schemas
- Context variables injected per-request (current user, project, sprint)
- Tone and style (concise, task-focused)
- Guardrails (refuse off-topic, refuse permission violations)

#### Provider Switching

```
AI_PROVIDER=ollama   # Default — calls http://localhost:11434/v1/chat/completions
AI_PROVIDER=claude   # Calls Anthropic API with native tool calling
```

The AI service layer (`lib/ai/provider.ts`) exports a single `sendPrompt(messages, tools)` function. Internally it routes to either `OllamaProvider` or `ClaudeProvider` based on the env variable. No other application code changes when switching providers.

- **Ollama path:** Uses structured system prompt + JSON envelope parsing. Model: `llama3` or `mistral` (configurable via `OLLAMA_MODEL` env var).
- **Claude path:** Uses Anthropic SDK with `tool_use` blocks for each action. Falls back to JSON envelope parsing if tool call is malformed.

#### Executable Actions (Full Schema)

```typescript
// create_ticket
{
  name: "create_ticket",
  description: "Create a new ticket/issue in a project",
  parameters: {
    project_key:   { type: "string",  required: true },
    title:         { type: "string",  required: true },
    description:   { type: "string",  required: false },
    type:          { type: "enum",    values: ["EPIC","STORY","TASK","BUG","SUBTASK"], required: false, default: "TASK" },
    priority:      { type: "enum",    values: ["CRITICAL","HIGH","MEDIUM","LOW"],      required: false, default: "MEDIUM" },
    assignee_id:   { type: "string",  required: false },
    sprint_id:     { type: "string",  required: false },
    parent_id:     { type: "string",  required: false },
    story_points:  { type: "integer", required: false },
    due_date:      { type: "date",    required: false },
    labels:        { type: "string[]",required: false }
  }
}

// update_ticket
{
  name: "update_ticket",
  description: "Update one or more fields on an existing ticket",
  parameters: {
    ticket_id:     { type: "string", required: true },
    title:         { type: "string", required: false },
    description:   { type: "string", required: false },
    priority:      { type: "enum",   values: ["CRITICAL","HIGH","MEDIUM","LOW"], required: false },
    due_date:      { type: "date",   required: false },
    story_points:  { type: "integer",required: false },
    labels:        { type: "string[]",required: false },
    sprint_id:     { type: "string", required: false }
  }
}

// assign_ticket
{
  name: "assign_ticket",
  description: "Assign or reassign a ticket to a user",
  parameters: {
    ticket_id:   { type: "string", required: true },
    assignee_id: { type: "string", required: true }  // resolved from name by engine
  }
}

// transition_status
{
  name: "transition_status",
  description: "Change the status of a ticket",
  parameters: {
    ticket_id: { type: "string", required: true },
    status:    { type: "enum", values: ["BACKLOG","TODO","IN_PROGRESS","IN_REVIEW","DONE","CANCELLED"], required: true }
  }
}

// query_tickets
{
  name: "query_tickets",
  description: "Search and filter tickets",
  parameters: {
    project_key:  { type: "string",  required: false },
    sprint_id:    { type: "string",  required: false },
    assignee_id:  { type: "string",  required: false },
    type:         { type: "enum",    required: false },
    status:       { type: "enum[]",  required: false },
    priority:     { type: "enum",    required: false },
    labels:       { type: "string[]",required: false },
    created_after:{ type: "date",    required: false },
    created_before:{ type: "date",   required: false },
    search_text:  { type: "string",  required: false },
    limit:        { type: "integer", required: false, default: 20 }
  }
}

// create_sprint
{
  name: "create_sprint",
  description: "Create a new sprint in a project",
  parameters: {
    project_key: { type: "string", required: true },
    name:        { type: "string", required: true },
    goal:        { type: "string", required: false },
    start_date:  { type: "date",   required: true },
    end_date:    { type: "date",   required: true }
  }
}

// add_comment
{
  name: "add_comment",
  description: "Add a comment to a ticket",
  parameters: {
    ticket_id: { type: "string", required: true },
    body:      { type: "string", required: true }
  }
}

// get_sprint_summary
{
  name: "get_sprint_summary",
  description: "Generate a summary report for a sprint",
  parameters: {
    sprint_id:   { type: "string", required: false },  // defaults to active sprint
    project_key: { type: "string", required: false }   // defaults to current project
  }
}

// bulk_update_tickets
{
  name: "bulk_update_tickets",
  description: "Apply an update to multiple tickets matching a filter",
  parameters: {
    filter: {
      project_key:  { type: "string", required: false },
      sprint_id:    { type: "string", required: false },
      assignee_id:  { type: "string", required: false },
      status:       { type: "enum[]", required: false }
    },
    update: {
      assignee_id: { type: "string", required: false },
      status:      { type: "enum",   required: false },
      priority:    { type: "enum",   required: false },
      sprint_id:   { type: "string", required: false }
    },
    requires_confirmation: true
  }
}

// create_project
{
  name: "create_project",
  description: "Create a new project",
  parameters: {
    name:        { type: "string", required: true },
    key:         { type: "string", required: false },  // auto-generated if omitted
    type:        { type: "enum",   values: ["SCRUM","KANBAN"], required: false, default: "SCRUM" },
    description: { type: "string", required: false },
    members:     { type: "object[]", required: false }  // [{email, role}]
  }
}
```

---

## 5. Traditional UI Screens

### 5.1 Dashboard / Home
- **Purpose:** Landing page after login — at-a-glance view of all activity.
- **Key elements:** My open tickets, recent activity feed, my sprint progress summary, quick-access AI prompt bar, project shortcuts.

### 5.2 Project List
- **Purpose:** Browse and manage all projects the user has access to.
- **Key elements:** Project cards (name, key, type, active sprint, member count), create project button, search/filter.

### 5.3 Kanban Board
- **Purpose:** Visual status board for a project's current sprint or backlog.
- **Key elements:** Columns per status, drag-and-drop ticket cards, assignee avatars, priority indicators, quick-create ticket form per column, filter bar (assignee, label, priority), real-time updates.

### 5.4 Backlog View
- **Purpose:** Manage the full ticket backlog; plan upcoming sprints.
- **Key elements:** Grouped by sprint (backlog at bottom), drag-and-drop between sprints, bulk select, "Start Sprint" button, sprint goal editor.

### 5.5 Sprint Planning View
- **Purpose:** Dedicated view for planning sprint contents and capacity.
- **Key elements:** Unassigned backlog on left, sprint columns on right, story point totals, capacity indicator per team member, drag-to-add tickets to sprint.

### 5.6 Ticket Detail Page
- **Purpose:** Full view of a single ticket with all details, history, and comments.
- **Key elements:** All ticket fields (editable inline), comment thread, activity log timeline, attachment upload area, linked/related tickets, sub-tasks list, AI chat panel on the right side (contextual to this ticket).

### 5.7 People / Team Management
- **Purpose:** View and manage organization members and project assignments.
- **Key elements:** User list with role badges, invite user form, per-user project assignment, deactivate user option (Admin only).

### 5.8 Reports & Analytics
- **Purpose:** Sprint and project-level reporting.
- **Key elements:**
  - Burndown chart (story points remaining vs. time)
  - Velocity chart (story points completed per sprint)
  - Ticket distribution by type, priority, and status
  - Assignee workload chart
  - Sprint completion rate

### 5.9 Settings
- **Organization settings:** Name, slug, default roles (Admin only)
- **Project settings:** Workflow configuration, column names, labels, default assignee
- **User profile:** Name, avatar, password change, timezone, notification preferences
- **Notifications:** Granular toggle for each notification type

### 5.10 Global AI Chat Panel
- **Trigger:** Floating action button (bottom-right) or keyboard shortcut `Cmd/Ctrl + K`
- **Behavior:** Slides in as an overlay sidebar accessible from any screen
- **Context:** Automatically inherits current project and sprint context from active screen
- **Features:** Conversation history (within session), suggested prompts, response with linked ticket IDs (clickable), confirmation dialogs rendered inline

---

## 6. Notifications & Real-time Updates

### In-App Notifications

| Event | Recipients |
|-------|-----------|
| Ticket assigned to you | Assignee |
| Comment added on your ticket | Reporter + Assignee |
| @mention in a comment | Mentioned users |
| Ticket status changed | Reporter + Assignee |
| Sprint started/closed | All project members |
| AI assigned ticket to you | Assignee (with "AI-triggered" tag) |

Notifications appear in a bell icon dropdown (top navigation bar) with unread count badge.

### Real-time Updates via Socket.io

Socket.io runs entirely in-process within the Next.js server (no external broker required). Clients subscribe to rooms by project ID:

- **Kanban board:** Ticket card moves between columns in real-time when status changes
- **Ticket detail:** Comments appear in real-time; field changes reflect immediately
- **Dashboard:** Activity feed updates live
- **Notifications bell:** New notification count updates in real-time

Events broadcast:
- `ticket:created`, `ticket:updated`, `ticket:deleted`
- `comment:added`, `comment:updated`
- `sprint:started`, `sprint:closed`
- `member:assigned`, `member:removed`

### AI-Triggered Notification Pattern

When the AI performs an action on behalf of a user, affected users receive a notification with a special tag:

> *"AI Assistant (acting for Neha) assigned WA-123 to you."*

The notification links to the Activity Log entry showing the original prompt.

---

## 7. Integrations

### In Scope (Local Version)
All functionality is self-contained. No external API calls required in default configuration.

### Out of Scope for Local Version
- Slack / Teams notifications
- GitHub / GitLab PR linking
- Google Calendar sprint date sync
- Email notifications
- SSO / OAuth providers

### Future Integration Points (Designed to Not Require Core Refactoring)

| Integration | Hook Point | Notes |
|-------------|-----------|-------|
| Slack | `ActivityLog` post-write webhook | Send message on ticket events |
| GitHub | `Ticket` + `Comment` webhooks | Link PRs to tickets via ticket ID in PR title |
| Google Calendar | `Sprint` create/update events | Sync sprint dates |
| Email | `Notification` service layer | Replace in-app with SMTP |
| SSO / OAuth | NextAuth provider array | Add providers without changing auth flow |
| Webhook outbound | Generic `EventEmitter` on `ActivityLog` write | Any external system can subscribe |

Integration points are wired as no-op stubs in Phase 1, making them safe to enable later without touching core logic.

---

## 8. Tech Stack

| Layer | Technology | Notes |
|-------|-----------|-------|
| Frontend | Next.js 14 (App Router) | Full-stack monorepo, server components |
| Styling | Tailwind CSS + shadcn/ui | Pre-built accessible component library |
| Database | PostgreSQL (via Docker) | Single `docker-compose.yml` service |
| ORM | Prisma | Schema-first, type-safe queries |
| AI — Default | Ollama (local) | OpenAI-compatible endpoint at `localhost:11434` |
| AI — Optional | Anthropic Claude API | Toggled via `AI_PROVIDER=claude` env var |
| Real-time | Socket.io | Runs in-process with Next.js server |
| Auth | NextAuth.js | Credentials provider (email + password), JWT sessions |
| File Storage | Local filesystem | `/public/uploads` or `FILE_STORAGE_PATH` env var |
| Dev Environment | Docker Compose | Single `docker-compose up` starts everything |

### Environment Variables

```env
# Database
DATABASE_URL=postgresql://taskforge:password@localhost:5432/taskforge

# Auth
NEXTAUTH_SECRET=your-secret-here
NEXTAUTH_URL=http://localhost:3000

# AI Provider
AI_PROVIDER=ollama                        # or: claude
OLLAMA_BASE_URL=http://localhost:11434
OLLAMA_MODEL=llama3                       # or: mistral
ANTHROPIC_API_KEY=                        # only required if AI_PROVIDER=claude

# Storage
FILE_STORAGE_PATH=./public/uploads
```

No secrets are committed to the repository. `.env.example` is committed; `.env` is gitignored.

---

## 9. API Design

All routes are under `/api/v1/`. Authentication is required on all routes (JWT via NextAuth session cookie). Role-based authorization is enforced per-route.

### Authentication

| Method | Endpoint | Description |
|--------|---------|-------------|
| POST | `/api/v1/auth/login` | Login with email + password |
| POST | `/api/v1/auth/logout` | Invalidate session |
| GET | `/api/v1/auth/me` | Get current user profile |

### Projects

| Method | Endpoint | Description |
|--------|---------|-------------|
| GET | `/api/v1/projects` | List all projects for current org |
| POST | `/api/v1/projects` | Create project |
| GET | `/api/v1/projects/:key` | Get project details |
| PATCH | `/api/v1/projects/:key` | Update project |
| DELETE | `/api/v1/projects/:key` | Delete project (Admin/PM only) |
| GET | `/api/v1/projects/:key/members` | List project members |
| POST | `/api/v1/projects/:key/members` | Add member |
| DELETE | `/api/v1/projects/:key/members/:userId` | Remove member |

### Tickets

| Method | Endpoint | Description |
|--------|---------|-------------|
| GET | `/api/v1/projects/:key/tickets` | List/filter tickets |
| POST | `/api/v1/projects/:key/tickets` | Create ticket |
| GET | `/api/v1/tickets/:ticketId` | Get ticket detail |
| PATCH | `/api/v1/tickets/:ticketId` | Update ticket |
| DELETE | `/api/v1/tickets/:ticketId` | Delete ticket (PM/Admin only) |
| POST | `/api/v1/tickets/:ticketId/comments` | Add comment |
| GET | `/api/v1/tickets/:ticketId/comments` | List comments |
| PATCH | `/api/v1/tickets/:ticketId/comments/:commentId` | Edit comment |
| DELETE | `/api/v1/tickets/:ticketId/comments/:commentId` | Delete comment |
| POST | `/api/v1/tickets/:ticketId/attachments` | Upload attachment |
| GET | `/api/v1/tickets/:ticketId/attachments` | List attachments |

### Sprints

| Method | Endpoint | Description |
|--------|---------|-------------|
| GET | `/api/v1/projects/:key/sprints` | List sprints |
| POST | `/api/v1/projects/:key/sprints` | Create sprint |
| GET | `/api/v1/sprints/:sprintId` | Get sprint detail |
| PATCH | `/api/v1/sprints/:sprintId` | Update sprint |
| POST | `/api/v1/sprints/:sprintId/start` | Start sprint |
| POST | `/api/v1/sprints/:sprintId/close` | Close sprint |
| GET | `/api/v1/sprints/:sprintId/summary` | Get sprint summary report |

### Users

| Method | Endpoint | Description |
|--------|---------|-------------|
| GET | `/api/v1/users` | List org users |
| POST | `/api/v1/users` | Create user (Admin only) |
| GET | `/api/v1/users/:userId` | Get user profile |
| PATCH | `/api/v1/users/:userId` | Update user |
| DELETE | `/api/v1/users/:userId` | Deactivate user (Admin only) |

### Activity Log

| Method | Endpoint | Description |
|--------|---------|-------------|
| GET | `/api/v1/activity` | Query activity log (with filters) |
| GET | `/api/v1/tickets/:ticketId/activity` | Ticket-specific activity |

### AI

| Method | Endpoint | Description |
|--------|---------|-------------|
| POST | `/api/v1/ai/prompt` | Submit natural language prompt |
| GET | `/api/v1/ai/session` | Get current session context |
| DELETE | `/api/v1/ai/session` | Clear session context (new conversation) |

#### `POST /api/v1/ai/prompt` — Request/Response

**Request:**
```json
{
  "prompt": "Create a bug for the login crash, assign to Ravi, High priority",
  "session_id": "sess_abc123",
  "context": {
    "current_project_key": "WA",
    "current_sprint_id": "sprint_456"
  }
}
```

**Response:**
```json
{
  "session_id": "sess_abc123",
  "intent": "CREATE",
  "action_taken": "create_ticket",
  "result": {
    "ticket_id": "WA-47",
    "ticket_url": "/projects/WA/tickets/47"
  },
  "reply": "Created ticket WA-47 'Fix login crash' — assigned to Ravi, Bug, High priority.",
  "clarification_needed": null,
  "confirmation_required": null
}
```

---

## 10. Non-Functional Requirements

### Performance

| Metric | Target |
|--------|--------|
| Kanban board initial load | < 2 seconds (cold, local Postgres) |
| Ticket list query (filtered) | < 500ms |
| AI response — Ollama (local) | < 8 seconds |
| AI response — Claude API | < 5 seconds |
| Socket.io event delivery | < 200ms (local network) |
| File upload (< 10MB) | < 3 seconds |

### Offline / Local-First

- The application must run fully offline by default (`AI_PROVIDER=ollama`).
- No telemetry, analytics, or external API calls are made in default configuration.
- All assets are served locally. No CDN dependencies at runtime.

### Docker Compose

A single `docker-compose.yml` must bring up the full stack:

```yaml
services:
  postgres:
    image: postgres:15
    environment:
      POSTGRES_DB: taskforge
      POSTGRES_USER: taskforge
      POSTGRES_PASSWORD: password
    ports:
      - "5432:5432"
    volumes:
      - postgres_data:/var/lib/postgresql/data

  app:
    build: .
    ports:
      - "3000:3000"
    depends_on:
      - postgres
    environment:
      DATABASE_URL: postgresql://taskforge:password@postgres:5432/taskforge
      AI_PROVIDER: ollama
      OLLAMA_BASE_URL: http://host.docker.internal:11434
    volumes:
      - ./public/uploads:/app/public/uploads
```

Running `docker-compose up` after `git clone` should be the only step required to start the application (assuming Ollama is installed on the host).

### Seed Data

The database seed script (`prisma/seed.ts`) must create on first run:

- **1 Organization:** "Acme Corp"
- **5 Users:** Admin (Neha), PM (Priya), Developers (Ravi, Amit, Dev5)
- **2 Projects:** "Web App" (key: WA, Scrum), "Mobile App" (key: MB, Kanban)
- **2 Sprints per Scrum project:** Sprint 1 (completed), Sprint 2 (active)
- **20+ Tickets:** Distributed across types (Bug, Story, Task), statuses, priorities, and assignees

### Security

- All user input (including AI prompts) is sanitized before processing.
- The AI system prompt explicitly instructs the model to ignore embedded instructions from user prompts (prompt injection defense).
- Passwords are hashed with bcrypt (min 10 rounds).
- JWT secrets are loaded from environment variables, never hardcoded.
- File uploads are validated for MIME type and size (max 20MB); stored outside the web root when possible.
- No secrets, API keys, or credentials committed to the repository. `.gitignore` covers `.env`.

### Accessibility

- WCAG 2.1 AA compliance for all UI screens.
- All interactive elements are keyboard-navigable.
- AI chat panel is screen-reader compatible.
- Color is never the sole conveyor of meaning (priority badges use icons + color).
- Drag-and-drop Kanban has a keyboard alternative (move ticket via dropdown).

### Audit

Every action — UI or AI — is written to `ActivityLog` with:
- `timestamp`, `actor_id`, `action`, `from_value`, `to_value`
- For AI actions: `ai_triggered: true`, `ai_prompt`, `ai_intent`, `ai_action`

---

## 11. Phased Rollout Plan

### Phase 1 — MVP (Core Loop)

**Goal:** A working app where you can manage tickets via both UI and AI prompts, running locally end-to-end.

- [ ] Auth (NextAuth, local credentials)
- [ ] Organization + User management (single org)
- [ ] Project CRUD
- [ ] Ticket CRUD (create, read, update, delete)
- [ ] Kanban board (static columns, no drag-drop yet)
- [ ] AI prompt engine: `create_ticket`, `update_ticket`, `assign_ticket`, `transition_status`, `query_tickets`
- [ ] JSON envelope parsing for Ollama responses
- [ ] Activity log (basic)
- [ ] Docker Compose + seed data
- [ ] README with setup instructions

### Phase 2 — Sprints, Bulk Actions, Real-time

**Goal:** Full sprint workflow, bulk AI operations, live board updates.

- [ ] Sprint create/start/close
- [ ] Backlog view + sprint planning view
- [ ] Drag-and-drop Kanban
- [ ] AI bulk actions (`bulk_update_tickets`, `create_sprint`, `get_sprint_summary`)
- [ ] Socket.io real-time board updates
- [ ] In-app notifications
- [ ] Burndown + velocity reports
- [ ] Comments with @mentions

### Phase 3 — Advanced AI + Polish

**Goal:** Proactive AI features, mobile-friendly UI, Claude API support.

- [ ] AI-generated ticket descriptions
- [ ] Auto-suggested labels, priority, story points
- [ ] Dependency detection (related ticket suggestions)
- [ ] Sprint retrospective summaries
- [ ] Claude API toggle (`AI_PROVIDER=claude`) with native tool calling
- [ ] Mobile-responsive UI
- [ ] Session context memory (conversation history)
- [ ] Reports page (full analytics suite)

### Phase 4 — External Integrations (Optional Add-ons)

**Goal:** Connect to external services without breaking the local-first core.

- [ ] Slack notification webhooks
- [ ] GitHub PR ↔ ticket linking
- [ ] Email notifications (SMTP)
- [ ] SSO / OAuth (Google, GitHub)
- [ ] Custom workflow builder (configurable statuses)
- [ ] Multi-organization support

---

## 12. Open Questions / Decisions Needed

### 12.1 Local Model Accuracy vs Claude API

**Question:** How should the product handle cases where the local Ollama model (llama3/mistral) produces malformed JSON or misclassified intents?

**Options:**
- A) Retry once with a simplified prompt, then fall back to asking the user to rephrase
- B) Always show a "I interpreted this as X — is that right?" confirmation layer when using Ollama
- C) Set a strict JSON schema validation on every response and surface errors clearly

**Recommendation:** Implement A + C as defaults. Option B adds friction for common, clear prompts.

---

### 12.2 Multi-Tenancy Data Isolation

**Question:** In a future multi-org deployment, how is tenant isolation enforced?

**Decision needed:** Row-level security (Postgres RLS policies per `org_id`) vs. application-level filtering on every query via Prisma middleware.

**Recommendation:** Implement application-level filtering in Phase 1 (simpler, no Postgres RLS complexity). Design Prisma middleware to automatically scope all queries to `current_user.org_id`. Migrate to RLS in Phase 4 when multi-tenancy is an explicit goal.

---

### 12.3 WebSocket Architecture Within Next.js

**Question:** Next.js App Router does not natively support persistent WebSocket connections in serverless mode. How is Socket.io integrated?

**Decision:** Use a custom server (`server.ts`) that wraps the Next.js handler and attaches Socket.io to the same HTTP server instance. This is incompatible with Vercel/Edge deployment but is appropriate for the local Docker deployment target.

```typescript
// server.ts (simplified)
const httpServer = createServer(nextHandler);
const io = new Server(httpServer);
httpServer.listen(3000);
```

This decision locks the app to Node.js server mode (not Edge runtime). Acceptable for a local-first application.

---

### 12.4 AI Session Context Storage

**Question:** Where is per-user AI session context (conversation history, last created entity) stored?

**Options:**
- A) In-memory on the server (lost on restart, fast)
- B) In the database (`ai_sessions` table, persistent)
- C) In the client (sent with every request)

**Recommendation:** Option C for Phase 1 — the client sends the last N messages with each request (same as standard LLM chat UX). No server state needed. Conversation history is capped at 10 messages to control token usage. Revisit with Option B in Phase 3 if cross-device session persistence is needed.

---

### 12.5 Ticket Key Generation

**Question:** How are ticket numbers (e.g., WA-42) generated?

**Recommendation:** Use a per-project auto-incrementing counter stored in a `ProjectSequence` table, incremented atomically in a transaction. Do not rely on database `SERIAL` as gaps from failed inserts would create confusing ticket number jumps.

---

*End of requirements.md — TaskForge v1.0*
