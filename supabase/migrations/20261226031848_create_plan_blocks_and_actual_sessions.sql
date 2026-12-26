create table public.plan_blocks (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  title text not null,
  day date not null,
  starts_at timestamptz not null,
  ends_at timestamptz not null,
  source text not null default 'manual' check (source in ('manual', 'calendar', 'ai')),
  external_id text,
  is_edited boolean not null default false,
  is_done boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  check (ends_at >= starts_at),
  unique (id, user_id)
);
create index plan_blocks_user_day_idx on public.plan_blocks (user_id, day);
create index plan_blocks_user_updated_idx on public.plan_blocks (user_id, updated_at);

create table public.actual_sessions (
  id uuid primary key,
  user_id uuid not null default auth.uid() references auth.users (id) on delete cascade,
  block_id uuid not null,
  started_at timestamptz not null,
  ended_at timestamptz,
  updated_at timestamptz not null default now(),
  deleted_at timestamptz,
  check (ended_at is null or ended_at >= started_at),
  -- 他の人の予定に記録を付けられないよう、持ち主もいっしょに確かめる
  foreign key (block_id, user_id) references public.plan_blocks (id, user_id) on delete cascade
);
create index actual_sessions_block_idx on public.actual_sessions (block_id, user_id);
create index actual_sessions_user_updated_idx on public.actual_sessions (user_id, updated_at);

alter table public.plan_blocks enable row level security;
alter table public.actual_sessions enable row level security;

revoke all on public.plan_blocks, public.actual_sessions from anon;
grant select, insert, update, delete on public.plan_blocks, public.actual_sessions to authenticated;

create policy "own rows" on public.plan_blocks for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
create policy "own rows" on public.actual_sessions for all to authenticated
  using ((select auth.uid()) = user_id) with check ((select auth.uid()) = user_id);
