-- Mini Org Brain: schema
-- Run this first in the Supabase SQL editor. You can run it again: it drops and recreates the brain schema.
-- Everything lives in the "brain" schema, which Supabase's REST API does not expose.
-- n8n connects to it directly over Postgres, using the session pooler.

drop schema if exists brain cascade;
create schema brain;

-- People ---------------------------------------------------------------
create table brain.people (
  id            bigint generated always as identity primary key,
  full_name     text not null unique,
  first_name    text generated always as (split_part(full_name, ' ', 1)) stored,
  email         text unique,
  role          text not null,
  team          text not null,
  slack_handle  text,
  status        text not null default 'active' check (status in ('active', 'left')),
  left_on       date,
  created_at    timestamptz not null default now()
);

-- Meetings -------------------------------------------------------------
create table brain.meetings (
  id              bigint generated always as identity primary key,
  title           text not null,
  meeting_date    date not null,
  attendees       text[] not null default '{}',
  summary         text,
  open_questions  text[] not null default '{}',
  source_url      text not null,
  source_doc_id   text unique,            -- Google Drive file id; re-ingesting the same doc updates this row
  raw_text        text,
  review_status   text not null default 'pending'
                  check (review_status in ('pending', 'confirmed', 'needs_edit')),
  ingested_at     timestamptz not null default now(),
  search          tsvector generated always as (
                    setweight(to_tsvector('english', coalesce(title, '')), 'A') ||
                    setweight(to_tsvector('english', coalesce(summary, '')), 'B') ||
                    setweight(to_tsvector('english', coalesce(raw_text, '')), 'C')
                  ) stored
);
create index meetings_search_idx on brain.meetings using gin (search);

-- Decisions ------------------------------------------------------------
create table brain.decisions (
  id          bigint generated always as identity primary key,
  meeting_id  bigint not null references brain.meetings (id) on delete cascade,
  topic       text not null,
  decision    text not null,
  rationale   text,
  decided_at  date not null,
  created_at  timestamptz not null default now(),
  search      tsvector generated always as (
                setweight(to_tsvector('english', coalesce(topic, '')), 'A') ||
                setweight(to_tsvector('english', coalesce(decision, '')), 'B') ||
                setweight(to_tsvector('english', coalesce(rationale, '')), 'C')
              ) stored
);
create index decisions_search_idx on brain.decisions using gin (search);
create index decisions_meeting_idx on brain.decisions (meeting_id);

-- Actions --------------------------------------------------------------
create table brain.actions (
  id              bigint generated always as identity primary key,
  meeting_id      bigint not null references brain.meetings (id) on delete cascade,
  description     text not null,
  owner_id        bigint references brain.people (id),
  owner_name_raw  text,                   -- the name as written in the notes, kept even if matching fails
  due_date        date,
  status          text not null default 'open'
                  check (status in ('open', 'in_progress', 'done', 'cancelled')),
  completed_at    date,
  created_at      timestamptz not null default now()
);
create index actions_owner_idx on brain.actions (owner_id);
create index actions_due_idx on brain.actions (due_date) where status in ('open', 'in_progress');

-- Candidates (fake ATS) -----------------------------------------------
create table brain.candidates (
  id                 bigint generated always as identity primary key,
  full_name          text not null,
  role               text not null,
  stage              text not null
                     check (stage in ('applied', 'screen', 'tech_interview', 'onsite', 'offer', 'hired', 'rejected')),
  stage_entered_at   date not null,
  hiring_manager_id  bigint references brain.people (id),
  source             text,
  source_url         text,
  created_at         timestamptz not null default now()
);

create table brain.candidate_stage_history (
  id            bigint generated always as identity primary key,
  candidate_id  bigint not null references brain.candidates (id) on delete cascade,
  stage         text not null,
  entered_at    date not null,
  exited_at     date
);

-- Suppliers and POs (fake ERP) -----------------------------------------
create table brain.suppliers (
  id             bigint generated always as identity primary key,
  name           text not null unique,
  category       text not null,
  country        text,
  owner_id       bigint references brain.people (id),
  status         text not null default 'active' check (status in ('active', 'onboarding', 'paused')),
  payment_terms  text,
  source_url     text
);

create table brain.purchase_orders (
  id                 bigint generated always as identity primary key,
  po_number          text not null unique,
  supplier_id        bigint not null references brain.suppliers (id),
  owner_id           bigint references brain.people (id),   -- nullable on purpose: unowned POs are a drift signal
  description        text not null,
  amount             numeric(12, 2) not null,
  currency           text not null default 'GBP',
  status             text not null
                     check (status in ('draft', 'awaiting_approval', 'approved', 'sent', 'received', 'closed', 'cancelled')),
  raised_on          date not null,
  status_changed_at  date not null,
  expected_delivery  date,
  source_url         text
);

-- Lock down --------------------------------------------------------------
-- RLS is on with no policies, so if someone ever adds this schema to the API, anon/authenticated still see nothing.
-- n8n connects as the postgres role, which bypasses RLS.
alter table brain.people                  enable row level security;
alter table brain.meetings                enable row level security;
alter table brain.decisions               enable row level security;
alter table brain.actions                 enable row level security;
alter table brain.candidates              enable row level security;
alter table brain.candidate_stage_history enable row level security;
alter table brain.suppliers               enable row level security;
alter table brain.purchase_orders         enable row level security;

revoke all on schema brain from public;
