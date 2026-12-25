-- Tombstones for records deleted on any device, so other devices remove their
-- local copies instead of re-uploading them on the next sync.

create table if not exists public.deleted_records (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  entity text not null check (entity in ('mistakes', 'questions')),
  client_id text not null check (char_length(client_id) between 1 and 200),
  deleted_at timestamptz not null default now(),
  unique (user_id, entity, client_id)
);

create index if not exists deleted_records_user_entity_idx
  on public.deleted_records (user_id, entity);

alter table public.deleted_records enable row level security;

drop policy if exists "Users manage own deleted records" on public.deleted_records;
create policy "Users manage own deleted records" on public.deleted_records
  for all to authenticated
  using (user_id = auth.uid())
  with check (user_id = auth.uid());

grant select, insert, update, delete on public.deleted_records to authenticated;
