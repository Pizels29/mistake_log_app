-- Mistake Log — initial Supabase schema
-- Apply with `supabase db push --remote` or paste into the Supabase SQL editor.
--
-- Design notes:
-- * Every user-owned row stores `user_id` and is protected by row level security.
-- * `client_id` stores the stable local Hive identifier so offline-first records
--   round-trip deterministically between local Hive storage and Supabase UUIDs.
-- * Mastery and review intervals are derived from `attempts`; they are not
--   stored, so they can never drift from the real history.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text,
  display_name text check (display_name is null or char_length(display_name) <= 80),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.subjects (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  client_id text,
  name text not null check (char_length(trim(name)) between 1 and 60),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.mistakes (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  client_id text,
  subject_id uuid references public.subjects(id) on delete set null,
  question text not null check (char_length(trim(question)) between 1 and 5000),
  topic text not null default '',
  difficulty text check (difficulty is null or difficulty in ('easy', 'medium', 'hard')),
  priority text not null default 'normal' check (priority in ('low', 'normal', 'high')),
  question_type text not null default 'openEnded' check (
    question_type in (
      'multipleChoice', 'multipleSelect', 'shortAnswer',
      'openEnded', 'numerical', 'imageBased'
    )
  ),
  answer_options jsonb not null default '[]'::jsonb
    check (jsonb_typeof(answer_options) = 'array'),
  correct_option_indexes jsonb not null default '[]'::jsonb
    check (jsonb_typeof(correct_option_indexes) = 'array'),
  accepted_answers jsonb not null default '[]'::jsonb
    check (jsonb_typeof(accepted_answers) = 'array'),
  model_answer text,
  explanation text,
  original_answer text,
  why_wrong text,
  notes text,
  source text,
  numerical_answer double precision,
  numerical_tolerance double precision
    check (numerical_tolerance is null or numerical_tolerance >= 0),
  tags text[] not null default '{}',
  archived boolean not null default false,
  reviewed_at timestamptz,
  image_path text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.collections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  client_id text,
  name text not null check (char_length(trim(name)) between 1 and 60),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.mistake_collections (
  mistake_id uuid not null references public.mistakes(id) on delete cascade,
  collection_id uuid not null references public.collections(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (mistake_id, collection_id)
);

create table if not exists public.questions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  client_id text,
  subject_id uuid references public.subjects(id) on delete set null,
  topic text not null check (char_length(trim(topic)) between 1 and 200),
  type text not null check (type in ('mcq', 'multipleSelect', 'numerical', 'shortAnswer')),
  prompt text not null check (char_length(trim(prompt)) between 1 and 5000),
  options jsonb check (options is null or jsonb_typeof(options) = 'array'),
  correct_answer jsonb not null,
  numerical_tolerance double precision
    check (numerical_tolerance is null or numerical_tolerance >= 0),
  explanation text not null,
  difficulty text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.practice_sessions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  client_id text,
  mode text not null default 'due' check (mode in ('due', 'weak', 'all')),
  subject_id uuid references public.subjects(id) on delete set null,
  question_ids jsonb not null default '[]'::jsonb
    check (jsonb_typeof(question_ids) = 'array'),
  answered_count integer not null default 0 check (answered_count >= 0),
  correct_count integer not null default 0 check (correct_count >= 0),
  started_at timestamptz not null default now(),
  completed_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint practice_sessions_correct_within_answered
    check (correct_count <= answered_count)
);

create table if not exists public.attempts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  client_id text,
  mistake_id uuid references public.mistakes(id) on delete set null,
  question_id uuid references public.questions(id) on delete set null,
  subject_id uuid references public.subjects(id) on delete set null,
  topic text not null default '',
  user_answer jsonb,
  is_correct boolean not null,
  source text not null default 'question'
    check (source in ('mistake', 'question')),
  self_assessed boolean not null default false,
  time_spent_seconds integer not null default 0 check (time_spent_seconds >= 0),
  session_id uuid references public.practice_sessions(id) on delete set null,
  attempted_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  constraint attempts_one_target
    check (not (mistake_id is not null and question_id is not null))
);

create table if not exists public.ai_analyses (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  mistake_id uuid not null unique references public.mistakes(id) on delete cascade,
  concept text not null,
  confirmed_facts jsonb not null default '[]'::jsonb
    check (jsonb_typeof(confirmed_facts) = 'array'),
  reasoning_error text not null,
  likely_causes jsonb not null default '[]'::jsonb
    check (jsonb_typeof(likely_causes) = 'array'),
  missing_prerequisites jsonb not null default '[]'::jsonb
    check (jsonb_typeof(missing_prerequisites) = 'array'),
  suggested_approach jsonb not null default '[]'::jsonb
    check (jsonb_typeof(suggested_approach) = 'array'),
  review_topics jsonb not null default '[]'::jsonb
    check (jsonb_typeof(review_topics) = 'array'),
  prompt_version text not null default 'v1',
  model text,
  generated_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.weakness_reports (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  summary text not null,
  patterns jsonb not null default '[]'::jsonb
    check (jsonb_typeof(patterns) = 'array'),
  prompt_version text not null default 'v1',
  model text,
  generated_at timestamptz not null default now(),
  created_at timestamptz not null default now()
);

-- Ensure any pre-existing tables have all expected columns.
alter table public.profiles add column if not exists email text;
alter table public.profiles add column if not exists display_name text;
alter table public.profiles add column if not exists created_at timestamptz not null default now();
alter table public.profiles add column if not exists updated_at timestamptz not null default now();

alter table public.subjects add column if not exists client_id text;
alter table public.subjects add column if not exists created_at timestamptz not null default now();
alter table public.subjects add column if not exists updated_at timestamptz not null default now();

alter table public.mistakes add column if not exists client_id text;
alter table public.mistakes add column if not exists subject_id uuid references public.subjects(id) on delete set null;
alter table public.mistakes add column if not exists question text not null default '';
alter table public.mistakes add column if not exists topic text not null default '';
alter table public.mistakes add column if not exists difficulty text;
alter table public.mistakes add column if not exists priority text not null default 'normal';
alter table public.mistakes add column if not exists question_type text not null default 'openEnded';
alter table public.mistakes add column if not exists answer_options jsonb not null default '[]'::jsonb;
alter table public.mistakes add column if not exists correct_option_indexes jsonb not null default '[]'::jsonb;
alter table public.mistakes add column if not exists accepted_answers jsonb not null default '[]'::jsonb;
alter table public.mistakes add column if not exists model_answer text;
alter table public.mistakes add column if not exists explanation text;
alter table public.mistakes add column if not exists original_answer text;
alter table public.mistakes add column if not exists why_wrong text;
alter table public.mistakes add column if not exists notes text;
alter table public.mistakes add column if not exists source text;
alter table public.mistakes add column if not exists numerical_answer double precision;
alter table public.mistakes add column if not exists numerical_tolerance double precision;
alter table public.mistakes add column if not exists tags text[] not null default '{}';
alter table public.mistakes add column if not exists archived boolean not null default false;
alter table public.mistakes add column if not exists reviewed_at timestamptz;
alter table public.mistakes add column if not exists image_path text;
alter table public.mistakes add column if not exists created_at timestamptz not null default now();
alter table public.mistakes add column if not exists updated_at timestamptz not null default now();

alter table public.collections add column if not exists client_id text;
alter table public.questions add column if not exists client_id text;
alter table public.practice_sessions add column if not exists client_id text;
alter table public.attempts add column if not exists client_id text;

-- ---------------------------------------------------------------------------
-- Ownership helpers (must be defined after tables exist)
-- ---------------------------------------------------------------------------

create or replace function public.owns_subject(p_subject_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select p_subject_id is null or exists (
    select 1 from public.subjects s
    where s.id = p_subject_id and s.user_id = auth.uid()
  );
$$;

create or replace function public.owns_mistake(p_mistake_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select p_mistake_id is null or exists (
    select 1 from public.mistakes m
    where m.id = p_mistake_id and m.user_id = auth.uid()
  );
$$;

create or replace function public.owns_question(p_question_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select p_question_id is null or exists (
    select 1 from public.questions q
    where q.id = p_question_id and q.user_id = auth.uid()
  );
$$;

create or replace function public.owns_session(p_session_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select p_session_id is null or exists (
    select 1 from public.practice_sessions p
    where p.id = p_session_id and p.user_id = auth.uid()
  );
$$;

create or replace function public.owns_collection(p_collection_id uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select p_collection_id is null or exists (
    select 1 from public.collections c
    where c.id = p_collection_id and c.user_id = auth.uid()
  );
$$;

-- ---------------------------------------------------------------------------
-- Indexes
-- ---------------------------------------------------------------------------

create unique index if not exists subjects_user_name_unique
  on public.subjects (user_id, lower(name));
create unique index if not exists subjects_user_client_id_unique
  on public.subjects (user_id, client_id) where client_id is not null;
create index if not exists subjects_user_id_idx on public.subjects (user_id);

create unique index if not exists collections_user_name_unique
  on public.collections (user_id, lower(name));
create unique index if not exists collections_user_client_id_unique
  on public.collections (user_id, client_id) where client_id is not null;
create index if not exists collections_user_id_idx on public.collections (user_id);

create unique index if not exists mistakes_user_client_id_unique
  on public.mistakes (user_id, client_id) where client_id is not null;
create index if not exists mistakes_user_created_idx
  on public.mistakes (user_id, created_at desc);
create index if not exists mistakes_user_subject_idx
  on public.mistakes (user_id, subject_id);
create index if not exists mistakes_user_archived_idx
  on public.mistakes (user_id, archived);
create index if not exists mistakes_user_topic_idx
  on public.mistakes (user_id, lower(topic));
create index if not exists mistakes_tags_gin_idx
  on public.mistakes using gin (tags);

create index if not exists mistake_collections_collection_idx
  on public.mistake_collections (collection_id);
create index if not exists mistake_collections_user_idx
  on public.mistake_collections (user_id);

create unique index if not exists questions_user_client_id_unique
  on public.questions (user_id, client_id) where client_id is not null;
create index if not exists questions_user_subject_idx
  on public.questions (user_id, subject_id);
create index if not exists questions_user_created_idx
  on public.questions (user_id, created_at desc);

create unique index if not exists practice_sessions_user_client_id_unique
  on public.practice_sessions (user_id, client_id) where client_id is not null;
create index if not exists practice_sessions_user_completed_idx
  on public.practice_sessions (user_id, completed_at desc);

create unique index if not exists attempts_user_client_id_unique
  on public.attempts (user_id, client_id) where client_id is not null;
create index if not exists attempts_user_attempted_idx
  on public.attempts (user_id, attempted_at desc);
create index if not exists attempts_user_mistake_idx
  on public.attempts (user_id, mistake_id);
create index if not exists attempts_user_question_idx
  on public.attempts (user_id, question_id);
create index if not exists attempts_user_subject_idx
  on public.attempts (user_id, subject_id);
create index if not exists attempts_session_idx
  on public.attempts (session_id);

create index if not exists ai_analyses_user_idx on public.ai_analyses (user_id);
create index if not exists weakness_reports_user_generated_idx
  on public.weakness_reports (user_id, generated_at desc);

-- ---------------------------------------------------------------------------
-- updated_at triggers
-- ---------------------------------------------------------------------------

do $$
declare
  table_name text;
begin
  foreach table_name in array array[
    'profiles', 'subjects', 'mistakes', 'collections', 'questions',
    'practice_sessions', 'ai_analyses'
  ]
  loop
    execute format(
      'drop trigger if exists set_updated_at on public.%I;', table_name
    );
    execute format(
      'create trigger set_updated_at before update on public.%I '
      'for each row execute function public.set_updated_at();',
      table_name
    );
  end loop;
end;
$$;

-- ---------------------------------------------------------------------------
-- Row level security
-- ---------------------------------------------------------------------------

alter table public.profiles enable row level security;
alter table public.subjects enable row level security;
alter table public.mistakes enable row level security;
alter table public.collections enable row level security;
alter table public.mistake_collections enable row level security;
alter table public.questions enable row level security;
alter table public.practice_sessions enable row level security;
alter table public.attempts enable row level security;
alter table public.ai_analyses enable row level security;
alter table public.weakness_reports enable row level security;

-- Drop first so the migration can be re-run while developing.
drop policy if exists "Users read own profile" on public.profiles;
drop policy if exists "Users insert own profile" on public.profiles;
drop policy if exists "Users update own profile" on public.profiles;
create policy "Users read own profile" on public.profiles
  for select to authenticated using (id = auth.uid());
create policy "Users insert own profile" on public.profiles
  for insert to authenticated with check (id = auth.uid());
create policy "Users update own profile" on public.profiles
  for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "Users manage own subjects" on public.subjects;
create policy "Users manage own subjects" on public.subjects
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "Users manage own mistakes" on public.mistakes;
create policy "Users manage own mistakes" on public.mistakes
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and public.owns_subject(subject_id));

drop policy if exists "Users manage own collections" on public.collections;
create policy "Users manage own collections" on public.collections
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

drop policy if exists "Users manage own mistake collections" on public.mistake_collections;
create policy "Users manage own mistake collections" on public.mistake_collections
  for all to authenticated
  using (user_id = auth.uid())
  with check (
    user_id = auth.uid()
    and public.owns_mistake(mistake_id)
    and public.owns_collection(collection_id)
  );

drop policy if exists "Users manage own questions" on public.questions;
create policy "Users manage own questions" on public.questions
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and public.owns_subject(subject_id));

drop policy if exists "Users manage own practice sessions" on public.practice_sessions;
create policy "Users manage own practice sessions" on public.practice_sessions
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and public.owns_subject(subject_id));

drop policy if exists "Users manage own attempts" on public.attempts;
create policy "Users manage own attempts" on public.attempts
  for all to authenticated
  using (user_id = auth.uid())
  with check (
    user_id = auth.uid()
    and public.owns_subject(subject_id)
    and public.owns_mistake(mistake_id)
    and public.owns_question(question_id)
    and public.owns_session(session_id)
  );

drop policy if exists "Users manage own ai analyses" on public.ai_analyses;
create policy "Users manage own ai analyses" on public.ai_analyses
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid() and public.owns_mistake(mistake_id));

drop policy if exists "Users manage own weakness reports" on public.weakness_reports;
create policy "Users manage own weakness reports" on public.weakness_reports
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

-- ---------------------------------------------------------------------------
-- Storage: private bucket for mistake photos
-- Path convention: mistake-images/<user_id>/<mistake_id>.<ext>
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values (
  'mistake-images',
  'mistake-images',
  false,
  5242880,
  array['image/jpeg', 'image/png', 'image/webp']
)
on conflict (id) do update
set public = false,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "Users read own mistake images" on storage.objects;
create policy "Users read own mistake images" on storage.objects
  for select to authenticated
  using (
    bucket_id = 'mistake-images'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "Users upload own mistake images" on storage.objects;
create policy "Users upload own mistake images" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'mistake-images'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "Users update own mistake images" on storage.objects;
create policy "Users update own mistake images" on storage.objects
  for update to authenticated
  using (
    bucket_id = 'mistake-images'
    and (storage.foldername(name))[1] = auth.uid()::text
  )
  with check (
    bucket_id = 'mistake-images'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

drop policy if exists "Users delete own mistake images" on storage.objects;
create policy "Users delete own mistake images" on storage.objects
  for delete to authenticated
  using (
    bucket_id = 'mistake-images'
    and (storage.foldername(name))[1] = auth.uid()::text
  );

-- ---------------------------------------------------------------------------
-- New user bootstrap: profile + default subjects
-- ---------------------------------------------------------------------------

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, email, display_name)
  values (
    new.id,
    new.email,
    nullif(new.raw_user_meta_data ->> 'display_name', '')
  )
  on conflict (id) do nothing;

  insert into public.subjects (user_id, client_id, name)
  values
    (new.id, 'mathematics', 'Mathematics'),
    (new.id, 'physics', 'Physics'),
    (new.id, 'chemistry', 'Chemistry'),
    (new.id, 'biology', 'Biology'),
    (new.id, 'english', 'English'),
    (new.id, 'history', 'History'),
    (new.id, 'computerScience', 'Computer Science'),
    (new.id, 'unassigned', 'Unassigned')
  on conflict do nothing;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------------------------------------------------------------------------
-- Function permissions
-- ---------------------------------------------------------------------------

grant execute on function public.set_updated_at() to authenticated;
grant execute on function public.owns_subject(uuid) to authenticated;
grant execute on function public.owns_mistake(uuid) to authenticated;
grant execute on function public.owns_question(uuid) to authenticated;
grant execute on function public.owns_session(uuid) to authenticated;
grant execute on function public.owns_collection(uuid) to authenticated;
