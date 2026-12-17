-- Mini Org Brain: views and functions
-- Run after 01_schema.sql. Safe to re-run.
--
-- The functions are the ONLY surface n8n (and so Claude) touches. Each MCP tool in n8n
-- runs one fixed statement, for example:   select * from brain.search_decisions($1)
-- The model fills in parameters; it never writes SQL.

-- Demo clock ---------------------------------------------------------------
-- Every "overdue / stuck / stale" calculation uses brain.today() instead of current_date.
-- brain.today() returns the 'as_of_date' setting if it is set, otherwise the real date.
-- 04_freeze_demo_date.sql pins it to 19 Nov 2026, which keeps the planted problems exactly
-- as designed however late you record the demo. Delete the setting to go back to real time.
create table if not exists brain.settings (
  key    text primary key,
  value  text not null
);
alter table brain.settings enable row level security;

create or replace function brain.today() returns date
language sql stable as $$
  select coalesce((select value::date from brain.settings where key = 'as_of_date'), current_date)
$$;

-- Helpers ----------------------------------------------------------------

-- Turns "second supplier motor controllers" into an OR full-text query, ranked by how many terms match.
create or replace function brain.or_query(p text) returns tsquery
language sql immutable as $$
  select websearch_to_tsquery('english', regexp_replace(trim(coalesce(p, '')), '\s+', ' or ', 'g'))
$$;

-- Lenient date parse: returns null instead of failing on rubbish from the LLM.
create or replace function brain.try_date(p text) returns date
language plpgsql stable as $$
begin
  if p is null or trim(p) = '' or lower(trim(p)) in ('null', 'none', 'n/a', 'tbc', 'unknown') then
    return null;
  end if;
  return trim(p)::date;
exception when others then
  return null;
end $$;

-- Safe jsonb array -> text[] (non-arrays become empty).
create or replace function brain.jtext_array(j jsonb) returns text[]
language sql immutable as $$
  select case when jsonb_typeof(j) = 'array'
              then array(select x from jsonb_array_elements_text(j) as t(x) where trim(x) <> '')
              else '{}'::text[] end
$$;

-- Match a name from the notes to people.id. Tries exact full name / first name / email handle,
-- then falls back to the first token ("Priya R." -> Priya). Returns null if no match OR ambiguous.
create or replace function brain.match_person(p_name text) returns bigint
language sql stable set search_path = brain, pg_temp as $$
  with n as (select lower(trim(p_name)) as v),
  exact as (
    select p.id from people p, n
    where n.v in (lower(p.full_name), lower(p.first_name), lower(split_part(coalesce(p.email, ''), '@', 1)))
  ),
  first_tok as (
    select p.id from people p, n
    where lower(p.first_name) = split_part(n.v, ' ', 1)
  )
  select case
    when (select count(*) from exact) = 1 then (select id from exact)
    when (select count(*) from exact) = 0 and (select count(*) from first_tok) = 1 then (select id from first_tok)
  end
$$;

-- Overview views (one place for "overdue", "stuck", "stale" logic) ------------

create or replace view brain.action_overview with (security_invoker = true) as
select
  a.id                                    as action_id,
  a.description,
  a.owner_id,
  coalesce(p.full_name, a.owner_name_raw) as owner_name,
  case
    when a.owner_id is null and a.owner_name_raw is null then 'unassigned'
    when a.owner_id is null then 'unmatched'
    else p.status
  end                                     as owner_status,
  a.due_date,
  a.status,
  a.status in ('open', 'in_progress')     as is_open,
  case when a.status in ('open', 'in_progress') and a.due_date < brain.today()
       then brain.today() - a.due_date end as days_overdue,
  m.id                                    as meeting_id,
  m.title                                 as meeting_title,
  m.meeting_date,
  m.source_url
from brain.actions a
join brain.meetings m on m.id = a.meeting_id
left join brain.people p on p.id = a.owner_id;

-- Candidates count as stuck once they have been in an active stage for more than 14 days.
create or replace view brain.candidate_overview with (security_invoker = true) as
select
  c.id                                       as candidate_id,
  c.full_name,
  c.role,
  c.stage,
  c.stage_entered_at,
  brain.today() - c.stage_entered_at          as days_in_stage,
  c.stage not in ('hired', 'rejected')       as is_active,
  c.stage not in ('hired', 'rejected')
    and brain.today() - c.stage_entered_at > 14 as is_stuck,
  hm.full_name                               as hiring_manager,
  c.source_url
from brain.candidates c
left join brain.people hm on hm.id = c.hiring_manager_id;

-- POs are stale once they have sat in draft/awaiting_approval for more than 14 days.
create or replace view brain.po_overview with (security_invoker = true) as
select
  po.id                                     as po_id,
  po.po_number,
  s.name                                    as supplier,
  po.description,
  po.amount,
  po.currency,
  po.status,
  po.owner_id,
  p.full_name                               as owner_name,
  coalesce(p.status, 'none')                as owner_status,
  po.raised_on,
  po.status_changed_at,
  brain.today() - po.status_changed_at       as days_in_status,
  po.expected_delivery,
  po.status not in ('received', 'closed', 'cancelled') as is_open,
  array_remove(array[
    case when po.owner_id is null then 'no owner' end,
    case when p.status = 'left' then 'owner has left (' || p.full_name || ')' end,
    case when po.status in ('draft', 'awaiting_approval') and brain.today() - po.status_changed_at > 14
         then 'stale: ' || po.status || ' for ' || (brain.today() - po.status_changed_at) || ' days' end
  ], null)                                  as flags,
  po.source_url
from brain.purchase_orders po
join brain.suppliers s on s.id = po.supplier_id
left join brain.people p on p.id = po.owner_id;

-- Drift views (browse these in the Supabase table editor) ---------------------

create or replace view brain.drift_overdue_actions with (security_invoker = true) as
select action_id, description, owner_name, owner_status, due_date, days_overdue, meeting_title, source_url
from brain.action_overview
where days_overdue > 0;

create or replace view brain.drift_owner_issues with (security_invoker = true) as
select action_id, description, owner_name, owner_status, due_date, meeting_title, source_url
from brain.action_overview
where is_open and owner_status in ('left', 'unmatched', 'unassigned');

create or replace view brain.drift_stuck_candidates with (security_invoker = true) as
select candidate_id, full_name, role, stage, days_in_stage, hiring_manager, source_url
from brain.candidate_overview
where is_stuck;

create or replace view brain.drift_po_issues with (security_invoker = true) as
select po_number, supplier, description, amount, currency, status, owner_name, days_in_status, flags, source_url
from brain.po_overview
where is_open and cardinality(flags) > 0;

-- MCP tool functions ----------------------------------------------------------

-- search_decisions: "what did we decide about X". Returns ALL matching decisions, newest first within
-- equal relevance, so contradictions between meetings surface side by side.
create or replace function brain.search_decisions(p_query text, p_limit int default 10)
returns table (decision_id bigint, topic text, decision text, rationale text, decided_at date,
               meeting_id bigint, meeting_title text, source_url text, relevance real)
language sql stable set search_path = brain, pg_temp as $$
  select d.id, d.topic, d.decision, d.rationale, d.decided_at,
         m.id, m.title, m.source_url,
         ts_rank(d.search, q.tsq)
  from decisions d
  join meetings m on m.id = d.meeting_id
  cross join (select brain.or_query(p_query) as tsq) q
  where d.search @@ q.tsq
  order by ts_rank(d.search, q.tsq) desc, d.decided_at desc
  limit coalesce(p_limit, 10)
$$;

-- search_meetings: "where is X / which meeting talked about Y".
create or replace function brain.search_meetings(p_query text, p_limit int default 5)
returns table (meeting_id bigint, title text, meeting_date date, summary text, source_url text, relevance real)
language sql stable set search_path = brain, pg_temp as $$
  select m.id, m.title, m.meeting_date, m.summary, m.source_url, ts_rank(m.search, q.tsq)
  from meetings m
  cross join (select brain.or_query(p_query) as tsq) q
  where m.search @@ q.tsq
  order by ts_rank(m.search, q.tsq) desc, m.meeting_date desc
  limit coalesce(p_limit, 5)
$$;

-- get_actions: every parameter optional. Text params because n8n's $fromAI sends '' for "not given".
-- p_overdue accepts true/false/yes/no/1/0.
create or replace function brain.get_actions(p_owner text default null, p_status text default null,
                                             p_overdue text default null, p_limit int default 50)
returns table (action_id bigint, description text, owner_name text, owner_status text, due_date date,
               status text, days_overdue int, meeting_id bigint, meeting_title text, meeting_date date,
               source_url text)
language sql stable set search_path = brain, pg_temp as $$
  with args as (
    select nullif(trim(p_owner), '')         as owner,
           nullif(lower(trim(p_status)), '') as status,
           case when lower(trim(coalesce(p_overdue, ''))) in ('true', 't', 'yes', 'y', '1') then true
                when lower(trim(coalesce(p_overdue, ''))) in ('false', 'f', 'no', 'n', '0') then false
           end                               as overdue
  )
  select ao.action_id, ao.description, ao.owner_name, ao.owner_status, ao.due_date, ao.status,
         ao.days_overdue, ao.meeting_id, ao.meeting_title, ao.meeting_date, ao.source_url
  from action_overview ao
  cross join args
  where (args.owner is null or ao.owner_name ilike '%' || args.owner || '%')
    and (args.status is null or ao.status = args.status)
    and (args.overdue is null or args.overdue = coalesce(ao.days_overdue > 0, false))
  order by ao.due_date nulls last, ao.action_id
  limit coalesce(p_limit, 50)
$$;

-- who_owns: looks across supplier relationships, POs, open roles and open actions.
create or replace function brain.who_owns(p_entity text)
returns table (entity_type text, entity text, owner_name text, owner_status text, detail text, source_url text)
language sql stable set search_path = brain, pg_temp as $$
  with q as (select nullif(trim(p_entity), '') as e, brain.or_query(p_entity) as tsq)
  select * from (
    select 'supplier'::text, s.name, coalesce(p.full_name, 'NO OWNER'), coalesce(p.status, 'none'),
           s.category || ' supplier (' || s.status || ')', s.source_url
    from suppliers s
    left join people p on p.id = s.owner_id
    cross join q
    where q.e is not null
      and (s.name ilike '%' || q.e || '%' or q.e ilike '%' || split_part(s.name, ' ', 1) || '%')

    union all
    select 'purchase_order', po.po_number, coalesce(po.owner_name, 'NO OWNER'), po.owner_status,
           po.supplier || ': ' || po.description || ' (' || po.status || ', ' || po.currency || ' ' || po.amount || ')',
           po.source_url
    from po_overview po
    cross join q
    where q.e is not null
      and (po.po_number ilike '%' || q.e || '%' or q.e ilike '%' || po.po_number || '%')

    union all
    select 'open_role', c.role, coalesce(c.hiring_manager, 'NO HIRING MANAGER'), coalesce(hm.status, 'none'),
           count(*) filter (where c.is_active) || ' active candidate(s)', null
    from candidate_overview c
    left join people hm on hm.full_name = c.hiring_manager
    cross join q
    where q.e is not null
      and (c.role ilike '%' || q.e || '%' or q.e ilike '%' || c.role || '%')
    group by c.role, c.hiring_manager, hm.status

    union all
    select 'action', ao.description, coalesce(ao.owner_name, 'NO OWNER'), ao.owner_status,
           'due ' || coalesce(ao.due_date::text, 'no date') || ', ' || ao.status || ', from "' || ao.meeting_title || '"',
           ao.source_url
    from action_overview ao
    cross join q
    where ao.is_open and to_tsvector('english', ao.description) @@ q.tsq
  ) r(entity_type, entity, owner_name, owner_status, detail, source_url)
  limit 25
$$;

-- candidate_status: by candidate name or role. Empty input = all active candidates.
create or replace function brain.candidate_status(p_query text default null)
returns table (candidate_id bigint, full_name text, role text, stage text, stage_entered_at date,
               days_in_stage int, is_stuck boolean, hiring_manager text, source_url text)
language sql stable set search_path = brain, pg_temp as $$
  with q as (select nullif(trim(p_query), '') as e)
  select c.candidate_id, c.full_name, c.role, c.stage, c.stage_entered_at, c.days_in_stage,
         c.is_stuck, c.hiring_manager, c.source_url
  from candidate_overview c
  cross join q
  where (q.e is null and c.is_active)
     or c.full_name ilike '%' || q.e || '%'
     or c.role ilike '%' || q.e || '%'
  order by c.is_active desc, c.days_in_stage desc
  limit 30
$$;

-- po_lookup: by PO number, supplier name or description. Empty input = all open POs.
create or replace function brain.po_lookup(p_query text default null)
returns table (po_number text, supplier text, description text, amount numeric, currency text, status text,
               owner_name text, owner_status text, raised_on date, days_in_status int,
               expected_delivery date, flags text[], source_url text)
language sql stable set search_path = brain, pg_temp as $$
  with q as (select nullif(trim(p_query), '') as e)
  select po.po_number, po.supplier, po.description, po.amount, po.currency, po.status,
         coalesce(po.owner_name, 'NO OWNER'), po.owner_status, po.raised_on, po.days_in_status,
         po.expected_delivery, po.flags, po.source_url
  from po_overview po
  cross join q
  where (q.e is null and po.is_open)
     or po.po_number ilike '%' || q.e || '%'
     or po.supplier ilike '%' || q.e || '%'
     or q.e ilike '%' || split_part(po.supplier, ' ', 1) || '%'
     or po.description ilike '%' || q.e || '%'
  order by cardinality(po.flags) desc, po.raised_on desc
  limit 30
$$;

-- get_meeting: one meeting with its decisions, actions and open questions.
create or replace function brain.get_meeting(p_id bigint)
returns jsonb
language sql stable set search_path = brain, pg_temp as $$
  select jsonb_build_object(
    'meeting_id',     m.id,
    'title',          m.title,
    'meeting_date',   m.meeting_date,
    'attendees',      m.attendees,
    'summary',        m.summary,
    'open_questions', m.open_questions,
    'review_status',  m.review_status,
    'source_url',     m.source_url,
    'decisions', coalesce((
      select jsonb_agg(jsonb_build_object('topic', d.topic, 'decision', d.decision, 'rationale', d.rationale) order by d.id)
      from decisions d where d.meeting_id = m.id), '[]'::jsonb),
    'actions', coalesce((
      select jsonb_agg(jsonb_build_object('description', ao.description, 'owner', ao.owner_name,
                                          'owner_status', ao.owner_status, 'due_date', ao.due_date,
                                          'status', ao.status, 'days_overdue', ao.days_overdue) order by ao.action_id)
      from action_overview ao where ao.meeting_id = m.id), '[]'::jsonb)
  )
  from meetings m
  where m.id = p_id
$$;

-- Drift workflow ---------------------------------------------------------------

create or replace function brain.drift_report()
returns jsonb
language sql stable set search_path = brain, pg_temp as $$
  select jsonb_build_object(
    'generated_on',         brain.today(),
    'overdue_actions',      coalesce((select jsonb_agg(to_jsonb(v) order by v.days_overdue desc) from drift_overdue_actions v), '[]'::jsonb),
    'action_owner_issues',  coalesce((select jsonb_agg(to_jsonb(v)) from drift_owner_issues v), '[]'::jsonb),
    'stuck_candidates',     coalesce((select jsonb_agg(to_jsonb(v) order by v.days_in_stage desc) from drift_stuck_candidates v), '[]'::jsonb),
    'po_issues',            coalesce((select jsonb_agg(to_jsonb(v)) from drift_po_issues v), '[]'::jsonb)
  )
$$;

-- Ingest workflow -------------------------------------------------------------
-- Payload shape (what the LLM's structured output + n8n adds):
-- {
--   "source_doc_id": "1AbC...", "source_url": "https://docs.google.com/document/d/1AbC.../edit",
--   "title": "...", "meeting_date": "2026-10-08", "attendees": ["Hannah", ...], "summary": "...",
--   "raw_text": "...",
--   "decisions": [{"topic": "...", "decision": "...", "rationale": "..."}],
--   "actions":   [{"description": "...", "owner": "Priya", "due_date": "2026-10-30" | null, "status": "open" | "done"}],
--   "open_questions": ["..."]
-- }
-- Re-ingesting the same source_doc_id replaces that meeting's decisions and actions.
create or replace function brain.ingest_meeting(p jsonb)
returns jsonb
language plpgsql volatile set search_path = brain, pg_temp as $$
declare
  v_meeting_id  bigint;
  v_date        date := coalesce(brain.try_date(p ->> 'meeting_date'), brain.today());
  v_item        jsonb;
  v_owner_raw   text;
  v_owner_id    bigint;
  v_owner       people%rowtype;
  v_due         date;
  v_unmatched   text[] := '{}';
  v_left        text[] := '{}';
  v_decisions   jsonb := '[]';
  v_actions     jsonb := '[]';
begin
  if coalesce(p ->> 'source_url', '') = '' then
    raise exception 'ingest_meeting: source_url is required';
  end if;
  -- A meeting someone corrected by hand in Slack is never silently overwritten by a re-ingest.
  if exists (select 1 from meetings m join corrections c on c.meeting_id = m.id
             where m.source_doc_id = nullif(p ->> 'source_doc_id', '')) then
    raise exception 'ingest_meeting: this doc''s meeting was corrected by hand in Slack; delete the meeting first to re-ingest it';
  end if;

  insert into meetings (title, meeting_date, attendees, summary, open_questions,
                        source_url, source_doc_id, raw_text, review_status, ingested_at)
  values (coalesce(nullif(p ->> 'title', ''), 'Untitled meeting'),
          v_date,
          brain.jtext_array(p -> 'attendees'),
          nullif(p ->> 'summary', ''),
          brain.jtext_array(p -> 'open_questions'),
          p ->> 'source_url',
          nullif(p ->> 'source_doc_id', ''),
          p ->> 'raw_text',
          'pending',
          now())
  on conflict (source_doc_id) do update
    set title = excluded.title, meeting_date = excluded.meeting_date, attendees = excluded.attendees,
        summary = excluded.summary, open_questions = excluded.open_questions,
        source_url = excluded.source_url, raw_text = excluded.raw_text,
        review_status = 'pending', ingested_at = now()
  returning id into v_meeting_id;

  delete from decisions where meeting_id = v_meeting_id;
  delete from actions   where meeting_id = v_meeting_id;

  for v_item in
    select value from jsonb_array_elements(
      case when jsonb_typeof(p -> 'decisions') = 'array' then p -> 'decisions' else '[]'::jsonb end)
  loop
    continue when coalesce(trim(v_item ->> 'decision'), '') = '';
    insert into decisions (meeting_id, topic, decision, rationale, decided_at)
    values (v_meeting_id,
            coalesce(nullif(trim(v_item ->> 'topic'), ''), left(v_item ->> 'decision', 80)),
            trim(v_item ->> 'decision'),
            nullif(trim(v_item ->> 'rationale'), ''),
            v_date);
    v_decisions := v_decisions || jsonb_build_array(jsonb_build_object(
      'topic', v_item ->> 'topic', 'decision', v_item ->> 'decision'));
  end loop;

  for v_item in
    select value from jsonb_array_elements(
      case when jsonb_typeof(p -> 'actions') = 'array' then p -> 'actions' else '[]'::jsonb end)
  loop
    continue when coalesce(trim(v_item ->> 'description'), '') = '';
    v_owner_raw := nullif(trim(v_item ->> 'owner'), '');
    v_owner_id  := brain.match_person(v_owner_raw);
    v_due       := brain.try_date(v_item ->> 'due_date');
    v_owner     := null;
    if v_owner_id is not null then
      select * into v_owner from people where id = v_owner_id;
      if v_owner.status = 'left' then
        v_left := array_append(v_left, v_owner.full_name);
      end if;
    elsif v_owner_raw is not null then
      v_unmatched := array_append(v_unmatched, v_owner_raw);
    end if;

    insert into actions (meeting_id, description, owner_id, owner_name_raw, due_date, status)
    values (v_meeting_id, trim(v_item ->> 'description'), v_owner_id, v_owner_raw, v_due,
            case when lower(v_item ->> 'status') = 'done' then 'done' else 'open' end);

    v_actions := v_actions || jsonb_build_array(jsonb_build_object(
      'description',  v_item ->> 'description',
      'owner',        coalesce(v_owner.full_name, v_owner_raw, 'UNASSIGNED'),
      'owner_status', case when v_owner_id is null then 'unmatched' else v_owner.status end,
      'due_date',     v_due));
  end loop;

  return jsonb_build_object(
    'meeting_id',           v_meeting_id,
    'title',                coalesce(nullif(p ->> 'title', ''), 'Untitled meeting'),
    'meeting_date',         v_date,
    'source_url',           p ->> 'source_url',
    'decisions',            v_decisions,
    'actions',              v_actions,
    'open_questions',       to_jsonb(brain.jtext_array(p -> 'open_questions')),
    'unmatched_owners',     to_jsonb(v_unmatched),
    'owners_who_have_left', to_jsonb(v_left)
  );
end $$;

-- After the Slack ✅ / ✏️. Accepts n8n's approval boolean too ('true'/'false').
create or replace function brain.set_meeting_review(p_meeting_id bigint, p_status text)
returns text
language plpgsql volatile set search_path = brain, pg_temp as $$
declare
  v_status text := case
    when lower(trim(p_status)) in ('confirmed', 'approved', 'approve', 'true', 'yes') then 'confirmed'
    when lower(trim(p_status)) in ('needs_edit', 'rejected', 'reject', 'disapproved', 'false', 'no') then 'needs_edit'
  end;
begin
  if v_status is null then
    raise exception 'set_meeting_review: unknown status %', p_status;
  end if;
  update meetings set review_status = v_status where id = p_meeting_id;
  if not found then
    raise exception 'set_meeting_review: no meeting %', p_meeting_id;
  end if;
  return v_status;
end $$;

-- Corrections (Slack "Needs edit" form) -------------------------------------------
-- Corrections change only the brain's structured copy of a meeting. The Google Doc is never
-- edited and the brain keeps read-only Drive access. Every change is logged here: who, when, old → new.
create table if not exists brain.corrections (
  id            bigint generated always as identity primary key,
  meeting_id    bigint not null references brain.meetings (id) on delete cascade,
  action_id     bigint references brain.actions (id) on delete set null,
  field         text not null check (field in ('owner', 'due_date', 'removed', 'note')),
  old_value     text,
  new_value     text,
  corrected_by  text not null,            -- Slack user id
  corrected_at  timestamptz not null default now()
);
create index if not exists corrections_meeting_idx on brain.corrections (meeting_id);
alter table brain.corrections enable row level security;

-- One meeting as the review form and the Slack message need it (same shape as ingest_meeting's result,
-- plus action ids and the list of active people for the owner picker). Removed actions are left out.
create or replace function brain.meeting_review(p_meeting_id bigint)
returns jsonb
language sql stable set search_path = brain, pg_temp as $$
  select jsonb_build_object(
    'meeting_id',     m.id,
    'title',          m.title,
    'meeting_date',   m.meeting_date,
    'source_url',     m.source_url,
    'review_status',  m.review_status,
    'decisions', coalesce((select jsonb_agg(jsonb_build_object('topic', d.topic, 'decision', d.decision) order by d.id)
                           from decisions d where d.meeting_id = m.id), '[]'::jsonb),
    'actions', coalesce((select jsonb_agg(jsonb_build_object(
                             'action_id',    a.id,
                             'description',  a.description,
                             'owner_id',     a.owner_id,
                             'owner',        coalesce(p.full_name, a.owner_name_raw, 'UNASSIGNED'),
                             'owner_status', case when a.owner_id is null then 'unmatched' else p.status end,
                             'due_date',     a.due_date,
                             'status',       a.status) order by a.id)
                         from actions a left join people p on p.id = a.owner_id
                         where a.meeting_id = m.id and a.status <> 'cancelled'), '[]'::jsonb),
    'open_questions', to_jsonb(m.open_questions),
    'unmatched_owners', coalesce((select jsonb_agg(distinct a.owner_name_raw) from actions a
                                  where a.meeting_id = m.id and a.owner_id is null
                                    and a.owner_name_raw is not null and a.status <> 'cancelled'), '[]'::jsonb),
    'owners_who_have_left', coalesce((select jsonb_agg(distinct p.full_name) from actions a join people p on p.id = a.owner_id
                                      where a.meeting_id = m.id and p.status = 'left' and a.status <> 'cancelled'), '[]'::jsonb),
    'people', coalesce((select jsonb_agg(jsonb_build_object('id', id, 'name', full_name) order by full_name)
                        from people where status = 'active'), '[]'::jsonb),
    'corrections', (select count(*) from corrections c where c.meeting_id = m.id))
  from meetings m
  where m.id = p_meeting_id
$$;

-- Applies the Slack form. p_changes is a list of {action_id, owner_id?, due_date?, remove?}.
-- Only real changes are applied and logged; the meeting is then marked confirmed.
create or replace function brain.correct_meeting(p_meeting_id bigint, p_changes jsonb, p_note text, p_user text)
returns jsonb
language plpgsql volatile set search_path = brain, pg_temp as $$
declare
  v_item      jsonb;
  v_action    actions%rowtype;
  v_owner_id  bigint;
  v_due       date;
  v_old       text;
  v_new       text;
  v_count     int := 0;
  v_note      text := nullif(trim(coalesce(p_note, '')), '');
begin
  if coalesce(trim(p_user), '') = '' then
    raise exception 'correct_meeting: user is required';
  end if;
  perform 1 from meetings where id = p_meeting_id;
  if not found then
    raise exception 'correct_meeting: no meeting %', p_meeting_id;
  end if;

  for v_item in
    select value from jsonb_array_elements(
      case when jsonb_typeof(p_changes) = 'array' then p_changes else '[]'::jsonb end)
  loop
    select * into v_action from actions
    where id = (v_item ->> 'action_id')::bigint and meeting_id = p_meeting_id
    for update;
    if not found then
      raise exception 'correct_meeting: action % is not in meeting %', v_item ->> 'action_id', p_meeting_id;
    end if;

    if coalesce((v_item ->> 'remove')::boolean, false) then
      if v_action.status <> 'cancelled' then
        update actions set status = 'cancelled' where id = v_action.id;
        insert into corrections (meeting_id, action_id, field, old_value, new_value, corrected_by)
        values (p_meeting_id, v_action.id, 'removed', v_action.status, 'cancelled', p_user);
        v_count := v_count + 1;
      end if;
      continue;
    end if;

    v_owner_id := nullif(v_item ->> 'owner_id', '')::bigint;
    if v_owner_id is not null and v_owner_id is distinct from v_action.owner_id then
      select full_name into v_new from people where id = v_owner_id and status = 'active';
      if v_new is null then
        raise exception 'correct_meeting: person % is not an active employee', v_owner_id;
      end if;
      v_old := coalesce((select full_name from people where id = v_action.owner_id), v_action.owner_name_raw);
      update actions set owner_id = v_owner_id where id = v_action.id;
      insert into corrections (meeting_id, action_id, field, old_value, new_value, corrected_by)
      values (p_meeting_id, v_action.id, 'owner', v_old, v_new, p_user);
      v_count := v_count + 1;
    end if;

    v_due := brain.try_date(v_item ->> 'due_date');
    if v_due is not null and v_due is distinct from v_action.due_date then
      update actions set due_date = v_due where id = v_action.id;
      insert into corrections (meeting_id, action_id, field, old_value, new_value, corrected_by)
      values (p_meeting_id, v_action.id, 'due_date', v_action.due_date::text, v_due::text, p_user);
      v_count := v_count + 1;
    end if;
  end loop;

  if v_note is not null then
    insert into corrections (meeting_id, field, new_value, corrected_by)
    values (p_meeting_id, 'note', left(v_note, 2000), p_user);
  end if;

  update meetings set review_status = 'confirmed' where id = p_meeting_id;
  return jsonb_build_object('meeting_id', p_meeting_id, 'changes', v_count, 'note_saved', v_note is not null);
end $$;

-- Only the postgres role (n8n) may execute these.
revoke execute on all functions in schema brain from public;
