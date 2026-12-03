-- Poop Map v2: profiles, friends, and poop logs (location + type).
-- Run after schema.sql. Safe to run once.

-- Profiles --------------------------------------------------------------------
-- One row per user, holding the public username friends search for.

create table if not exists public.profiles (
  id          uuid primary key default auth.uid() references auth.users (id) on delete cascade,
  username    text not null unique check (username ~ '^[a-z0-9_]{3,20}$'),
  created_at  timestamptz not null default now()
);

grant select, insert, update on public.profiles to authenticated;
alter table public.profiles enable row level security;

create policy "Signed-in users can look up profiles"
  on public.profiles for select
  to authenticated
  using (true);

create policy "Users can create their own profile"
  on public.profiles for insert
  to authenticated
  with check ((select auth.uid()) = id);

create policy "Users can update their own profile"
  on public.profiles for update
  to authenticated
  using ((select auth.uid()) = id)
  with check ((select auth.uid()) = id);

-- Friendships -----------------------------------------------------------------
-- requester sends, addressee accepts. One row per pair.

create table if not exists public.friendships (
  id            uuid primary key default gen_random_uuid(),
  requester_id  uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  addressee_id  uuid not null references public.profiles (id) on delete cascade,
  status        text not null default 'pending' check (status in ('pending', 'accepted')),
  created_at    timestamptz not null default now(),
  check (requester_id <> addressee_id)
);

-- Only one friendship per pair, whichever direction it was sent.
create unique index if not exists friendships_pair_idx
  on public.friendships (least(requester_id, addressee_id), greatest(requester_id, addressee_id));
create index if not exists friendships_addressee_idx on public.friendships (addressee_id);

grant select, insert, delete on public.friendships to authenticated;
-- Only the status column can change, so accepting can't rewrite who the request is from.
grant update (status) on public.friendships to authenticated;
alter table public.friendships enable row level security;

create policy "Users see their own friendships"
  on public.friendships for select
  to authenticated
  using ((select auth.uid()) in (requester_id, addressee_id));

create policy "Users send friend requests as themselves"
  on public.friendships for insert
  to authenticated
  with check ((select auth.uid()) = requester_id and status = 'pending');

create policy "Addressee can accept a request"
  on public.friendships for update
  to authenticated
  using ((select auth.uid()) = addressee_id)
  with check ((select auth.uid()) = addressee_id and status = 'accepted');

create policy "Either side can remove a friendship"
  on public.friendships for delete
  to authenticated
  using ((select auth.uid()) in (requester_id, addressee_id));

-- True when the signed-in user and `other` are accepted friends.
create or replace function public.is_friend(other uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.friendships f
    where f.status = 'accepted'
      and (
        (f.requester_id = (select auth.uid()) and f.addressee_id = other)
        or (f.addressee_id = (select auth.uid()) and f.requester_id = other)
      )
  );
$$;

revoke execute on function public.is_friend(uuid) from public, anon;
grant execute on function public.is_friend(uuid) to authenticated;

-- Poop logs (posts) -----------------------------------------------------------
-- Every post is now a poop: where, what kind, and an optional photo.

alter table public.posts alter column image_path drop not null;

alter table public.posts
  add column if not exists latitude   double precision,
  add column if not exists longitude  double precision,
  add column if not exists place_name text,
  add column if not exists poop_type  text check (poop_type in ('long', 'short', 'hard', 'solid', 'liquid'));

-- Posts used to be visible to everyone signed in. Now: only you and your friends.
drop policy if exists "Signed-in users can read posts" on public.posts;

create policy "Users see their own and friends' posts"
  on public.posts for select
  to authenticated
  using ((select auth.uid()) = user_id or public.is_friend(user_id));
