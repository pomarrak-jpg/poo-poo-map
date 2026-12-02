-- Poop Map v4: tier ratings, profile pics + bios, saved places, comments, reactions.
-- Only adds things; nothing is dropped.

-- Tier rating on each poop ---------------------------------------------------

alter table public.posts
  add column if not exists rating text check (rating in ('F', 'D', 'C', 'B', 'A', 'S+'));

-- Profile pic + bio ----------------------------------------------------------
-- Profile pics live in the `photos` bucket under the user's own folder.

alter table public.profiles
  add column if not exists avatar_path text,
  add column if not exists bio text check (char_length(bio) <= 160);

-- How many friends someone has (friendships are private, so count them for the caller).
create or replace function public.friend_count(user_id uuid)
returns integer
language sql
stable
security definer
set search_path = ''
as $$
  select count(*)::integer from public.friendships f
  where f.status = 'accepted' and user_id in (f.requester_id, f.addressee_id);
$$;

revoke execute on function public.friend_count(uuid) from public, anon;
grant execute on function public.friend_count(uuid) to authenticated;

-- Saved places ---------------------------------------------------------------
-- Name a spot ("Home", "Work 3rd floor") to log there again in one tap. Private to you.

create table if not exists public.saved_places (
  id          uuid primary key default gen_random_uuid(),
  user_id     uuid not null default auth.uid() references auth.users (id) on delete cascade,
  name        text not null check (char_length(name) between 1 and 40),
  latitude    double precision not null,
  longitude   double precision not null,
  created_at  timestamptz not null default now()
);

create index if not exists saved_places_user_idx on public.saved_places (user_id);

grant select, insert, update, delete on public.saved_places to authenticated;
alter table public.saved_places enable row level security;

create policy "Users manage their own saved places"
  on public.saved_places for all
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

-- Who can see a post: its owner and the owner's friends.
create or replace function public.can_see_post(post uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select exists (
    select 1 from public.posts p
    where p.id = post
      and (p.user_id = (select auth.uid()) or public.is_friend(p.user_id))
  );
$$;

revoke execute on function public.can_see_post(uuid) from public, anon;
grant execute on function public.can_see_post(uuid) to authenticated;

-- Comments -------------------------------------------------------------------

create table if not exists public.comments (
  id          uuid primary key default gen_random_uuid(),
  post_id     uuid not null references public.posts (id) on delete cascade,
  user_id     uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  body        text not null check (char_length(body) between 1 and 500),
  created_at  timestamptz not null default now()
);

create index if not exists comments_post_idx on public.comments (post_id, created_at);
create index if not exists comments_user_idx on public.comments (user_id);

grant select, insert, delete on public.comments to authenticated;
alter table public.comments enable row level security;

create policy "See comments on posts you can see"
  on public.comments for select
  to authenticated
  using (public.can_see_post(post_id));

create policy "Comment as yourself on posts you can see"
  on public.comments for insert
  to authenticated
  with check ((select auth.uid()) = user_id and public.can_see_post(post_id));

create policy "Delete your own comments, or any on your post"
  on public.comments for delete
  to authenticated
  using (
    (select auth.uid()) = user_id
    or exists (select 1 from public.posts p where p.id = post_id and p.user_id = (select auth.uid()))
  );

-- Reactions ------------------------------------------------------------------

create table if not exists public.reactions (
  post_id     uuid not null references public.posts (id) on delete cascade,
  user_id     uuid not null default auth.uid() references public.profiles (id) on delete cascade,
  emoji       text not null check (emoji in ('💩', '🔥', '😂', '🤢', '😳', '👑')),
  created_at  timestamptz not null default now(),
  primary key (post_id, user_id, emoji)
);

create index if not exists reactions_user_idx on public.reactions (user_id);

grant select, insert, delete on public.reactions to authenticated;
alter table public.reactions enable row level security;

create policy "See reactions on posts you can see"
  on public.reactions for select
  to authenticated
  using (public.can_see_post(post_id));

create policy "React as yourself on posts you can see"
  on public.reactions for insert
  to authenticated
  with check ((select auth.uid()) = user_id and public.can_see_post(post_id));

create policy "Remove your own reactions"
  on public.reactions for delete
  to authenticated
  using ((select auth.uid()) = user_id);

-- Editing your own poops ------------------------------------------------------
-- Only the caption, types, and rating can change (not who posted it, where, or the photo).

grant update (caption, poop_types, poop_type, rating) on public.posts to authenticated;

create policy "Users can edit their own posts"
  on public.posts for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
