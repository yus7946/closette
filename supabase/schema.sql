-- Closette「みんなのクローゼット」用のデータベース（Supabase の SQL Editor で1回実行する）
-- 公開されるのは、写真を登録した服とニックネームだけ。本人の写真（アバター）は保存しない。

create table if not exists public.profiles (
  id uuid primary key references auth.users on delete cascade,
  nickname text not null check (char_length(nickname) between 1 and 20),
  bio text not null default '' check (char_length(bio) <= 80),
  skin text not null default 'natural' check (skin ~ '^[a-z]{1,16}$'),
  hanger text not null default 'auto' check (hanger ~ '^[a-z]{1,16}$'),
  is_public boolean not null default false,
  item_count int not null default 0,
  updated_at timestamptz not null default now()
);

create table if not exists public.closet_items (
  id text not null check (char_length(id) <= 40),
  user_id uuid not null references public.profiles(id) on delete cascade,
  type text not null check (type ~ '^[a-z]{1,16}$'),
  cat text not null check (cat ~ '^[a-z]{1,16}$'),
  color text not null check (color ~ '^#[0-9a-fA-F]{6}$'),
  name text not null default '' check (char_length(name) <= 40),
  brand text not null default '' check (char_length(brand) <= 40),
  size text not null default '' check (char_length(size) <= 12),
  seasons text[] not null default '{}',
  photo_path text not null,
  created_at timestamptz not null default now(),
  primary key (user_id, id)
);

create table if not exists public.likes (
  user_id uuid not null references auth.users on delete cascade default auth.uid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (user_id, owner_id)
);

create table if not exists public.reports (
  id bigint generated always as identity primary key,
  reporter uuid references auth.users on delete set null default auth.uid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  reason text not null default '' check (char_length(reason) <= 200),
  created_at timestamptz not null default now()
);

alter table public.profiles enable row level security;
alter table public.closet_items enable row level security;
alter table public.likes enable row level security;
alter table public.reports enable row level security;

create policy "profiles: read public or own" on public.profiles for select using (is_public or id = auth.uid());
create policy "profiles: insert own" on public.profiles for insert with check (id = auth.uid());
create policy "profiles: update own" on public.profiles for update using (id = auth.uid()) with check (id = auth.uid());
create policy "profiles: delete own" on public.profiles for delete using (id = auth.uid());

create policy "items: read if owner is public or own" on public.closet_items for select
  using (user_id = auth.uid() or exists (select 1 from public.profiles p where p.id = user_id and p.is_public));
create policy "items: write own" on public.closet_items for all using (user_id = auth.uid()) with check (user_id = auth.uid());

create policy "likes: read all" on public.likes for select using (true);
create policy "likes: add own" on public.likes for insert with check (user_id = auth.uid());
create policy "likes: remove own" on public.likes for delete using (user_id = auth.uid());

create policy "reports: add" on public.reports for insert with check (reporter = auth.uid());

-- 一覧用（いいね数つき）。呼び出した人の権限で動くので、非公開のクローゼットは出ない
create or replace view public.closet_cards with (security_invoker = true) as
  select p.id, p.nickname, p.bio, p.skin, p.hanger, p.item_count, p.updated_at,
         (select count(*) from public.likes l where l.owner_id = p.id)::int as likes
  from public.profiles p
  where p.is_public;

-- 服の写真の置き場所（だれでも見られる・書き込めるのは自分のフォルダだけ・1枚2MBまで）
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('closet', 'closet', true, 2097152, array['image/webp', 'image/png', 'image/jpeg'])
on conflict (id) do nothing;

create policy "closet images: upload to own folder" on storage.objects for insert to authenticated
  with check (bucket_id = 'closet' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "closet images: read own (needed for upsert)" on storage.objects for select to authenticated
  using (bucket_id = 'closet' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "closet images: update own" on storage.objects for update to authenticated
  using (bucket_id = 'closet' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "closet images: delete own" on storage.objects for delete to authenticated
  using (bucket_id = 'closet' and (storage.foldername(name))[1] = auth.uid()::text);
