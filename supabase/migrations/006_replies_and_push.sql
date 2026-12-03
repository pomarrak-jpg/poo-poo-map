-- Poop Map v6: replies to comments, and instant push notifications.
--
-- How push works:
--   1. Triggers write a row to `notifications` when someone logs a poop (to their friends),
--      reacts, comments, or replies.
--   2. Each new row calls the `send-push` Edge Function right away (pg_net), which sends it
--      through Apple Push to the recipient's phones.
--   3. Every 10 minutes, pg_cron asks `send-push` to resend anything still unseen after
--      an hour (once). Opening the app marks your notifications as seen.

create extension if not exists pg_net;
create extension if not exists pg_cron;

-- Replies -------------------------------------------------------------------

alter table public.comments
  add column if not exists reply_to_comment_id uuid references public.comments (id) on delete set null,
  add column if not exists reply_to_user_id uuid references public.profiles (id) on delete set null;

create index if not exists comments_reply_to_idx on public.comments (reply_to_comment_id);

-- Who a reply is to always comes from the comment being replied to, never from the app,
-- so nobody can aim a notification at a random person.
create or replace function public.set_reply_target()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  parent record;
begin
  new.reply_to_user_id := null;
  if new.reply_to_comment_id is not null then
    select c.user_id, c.post_id into parent
    from public.comments c where c.id = new.reply_to_comment_id;
    if parent is null or parent.post_id <> new.post_id then
      raise exception 'Can only reply to a comment on the same post';
    end if;
    new.reply_to_user_id := parent.user_id;
  end if;
  return new;
end;
$$;

drop trigger if exists comments_set_reply_target on public.comments;
create trigger comments_set_reply_target
  before insert on public.comments
  for each row execute function public.set_reply_target();

-- Device tokens ---------------------------------------------------------------

create table if not exists public.device_tokens (
  token        text primary key,
  user_id      uuid not null references auth.users (id) on delete cascade,
  environment  text not null check (environment in ('sandbox', 'production')),
  updated_at   timestamptz not null default now()
);

create index if not exists device_tokens_user_idx on public.device_tokens (user_id);

alter table public.device_tokens enable row level security;
-- No direct access from the app; it goes through register_device() below.

-- Saves this phone's push token for the signed-in user (moves it over if the phone
-- was last used by someone else).
create or replace function public.register_device(device_token text, env text)
returns void
language sql
security definer
set search_path = ''
as $$
  insert into public.device_tokens (token, user_id, environment, updated_at)
  values (device_token, (select auth.uid()), env, now())
  on conflict (token) do update
    set user_id = excluded.user_id, environment = excluded.environment, updated_at = now();
$$;

-- Stops push to this phone (on log out).
create or replace function public.unregister_device(device_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.device_tokens where token = device_token and user_id = (select auth.uid());
$$;

revoke execute on function public.register_device(text, text) from public, anon;
revoke execute on function public.unregister_device(text) from public, anon;
grant execute on function public.register_device(text, text) to authenticated;
grant execute on function public.unregister_device(text) to authenticated;

-- Notifications ---------------------------------------------------------------

create table if not exists public.notifications (
  id              uuid primary key default gen_random_uuid(),
  recipient_id    uuid not null references public.profiles (id) on delete cascade,
  actor_id        uuid not null references public.profiles (id) on delete cascade,
  kind            text not null check (kind in ('poop', 'reaction', 'comment', 'reply')),
  post_id         uuid references public.posts (id) on delete cascade,
  comment_id      uuid references public.comments (id) on delete cascade,
  emoji           text,
  created_at      timestamptz not null default now(),
  seen_at         timestamptz,
  push_count      integer not null default 0,
  last_pushed_at  timestamptz
);

create index if not exists notifications_recipient_idx on public.notifications (recipient_id, seen_at);
create index if not exists notifications_resend_idx on public.notifications (created_at) where seen_at is null;

alter table public.notifications enable row level security;
grant select on public.notifications to authenticated;
grant update (seen_at) on public.notifications to authenticated;

create policy "See your own notifications"
  on public.notifications for select
  to authenticated
  using ((select auth.uid()) = recipient_id);

create policy "Mark your own notifications seen"
  on public.notifications for update
  to authenticated
  using ((select auth.uid()) = recipient_id)
  with check ((select auth.uid()) = recipient_id);

-- Triggers that create notifications -----------------------------------------

create or replace function public.notify_friends_of_poop()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.notifications (recipient_id, actor_id, kind, post_id)
  select case when f.requester_id = new.user_id then f.addressee_id else f.requester_id end,
         new.user_id, 'poop', new.id
  from public.friendships f
  where f.status = 'accepted' and new.user_id in (f.requester_id, f.addressee_id);
  return new;
end;
$$;

drop trigger if exists posts_notify_friends on public.posts;
create trigger posts_notify_friends
  after insert on public.posts
  for each row execute function public.notify_friends_of_poop();

create or replace function public.notify_reaction()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid;
begin
  select p.user_id into owner from public.posts p where p.id = new.post_id;
  if owner is not null and owner <> new.user_id then
    insert into public.notifications (recipient_id, actor_id, kind, post_id, emoji)
    values (owner, new.user_id, 'reaction', new.post_id, new.emoji);
  end if;
  return new;
end;
$$;

drop trigger if exists reactions_notify on public.reactions;
create trigger reactions_notify
  after insert on public.reactions
  for each row execute function public.notify_reaction();

create or replace function public.notify_comment()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  owner uuid;
begin
  -- The person being replied to.
  if new.reply_to_user_id is not null and new.reply_to_user_id <> new.user_id then
    insert into public.notifications (recipient_id, actor_id, kind, post_id, comment_id)
    values (new.reply_to_user_id, new.user_id, 'reply', new.post_id, new.id);
  end if;
  -- The poop's owner (unless they wrote it, or already got the reply alert above).
  select p.user_id into owner from public.posts p where p.id = new.post_id;
  if owner is not null and owner <> new.user_id
     and owner is distinct from new.reply_to_user_id then
    insert into public.notifications (recipient_id, actor_id, kind, post_id, comment_id)
    values (owner, new.user_id, 'comment', new.post_id, new.id);
  end if;
  return new;
end;
$$;

drop trigger if exists comments_notify on public.comments;
create trigger comments_notify
  after insert on public.comments
  for each row execute function public.notify_comment();

-- Send each new notification right away -----------------------------------------

create or replace function public.push_notification()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  begin
    perform net.http_post(
      url := 'https://crublohachnsmvdictmm.supabase.co/functions/v1/send-push',
      body := jsonb_build_object('id', new.id),
      headers := '{"Content-Type": "application/json"}'::jsonb
    );
  exception when others then
    -- Never block a poop, comment, or reaction because push had a hiccup.
    null;
  end;
  return new;
end;
$$;

drop trigger if exists notifications_push on public.notifications;
create trigger notifications_push
  after insert on public.notifications
  for each row execute function public.push_notification();

-- These run from triggers only.
revoke execute on function public.set_reply_target() from public, anon, authenticated;
revoke execute on function public.notify_friends_of_poop() from public, anon, authenticated;
revoke execute on function public.notify_reaction() from public, anon, authenticated;
revoke execute on function public.notify_comment() from public, anon, authenticated;
revoke execute on function public.push_notification() from public, anon, authenticated;

-- Nudge again if still unseen after an hour (checked every 10 minutes) -----------

select cron.unschedule('poopmap-resend-push')
where exists (select 1 from cron.job where jobname = 'poopmap-resend-push');

select cron.schedule(
  'poopmap-resend-push',
  '*/10 * * * *',
  $$ select net.http_post(
       url := 'https://crublohachnsmvdictmm.supabase.co/functions/v1/send-push',
       body := '{"resend": true}'::jsonb,
       headers := '{"Content-Type": "application/json"}'::jsonb
     ) $$
);
