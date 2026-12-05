-- ============================================================
--  수학 대국 게시판
--  Supabase 대시보드 → SQL Editor → New query 에 전부 붙여넣고 Run
--  여러 번 실행해도 안전합니다(이미 있는 것은 그대로 두거나 새로 덮어씀).
-- ============================================================

-- 1) 게시판 관리자 목록 ---------------------------------------
create table if not exists public.board_admins (
  user_id    uuid primary key references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

-- 지금 로그인한 사람이 관리자인지 알려 주는 함수
create or replace function public.is_board_admin()
returns boolean
language sql stable security definer
set search_path = ''
as $$
  select exists (select 1 from public.board_admins where user_id = auth.uid());
$$;

-- 2) 글 -------------------------------------------------------
create table if not exists public.posts (
  id          bigint generated always as identity primary key,
  author_id   uuid not null default auth.uid() references auth.users(id) on delete cascade,
  author_nick text not null default '',
  author_tag  text not null default '',          -- 가린 학번 (예: 2025**34)
  category    text not null default '자유'
              check (category in ('공지', '질문', '풀이', '자유')),
  title       text not null check (char_length(btrim(title)) between 1 and 100),
  body        text not null check (char_length(btrim(body)) between 1 and 5000),
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists posts_created_idx  on public.posts (created_at desc);
create index if not exists posts_category_idx on public.posts (category, created_at desc);
create index if not exists posts_author_idx   on public.posts (author_id);

-- 3) 댓글 -----------------------------------------------------
create table if not exists public.comments (
  id          bigint generated always as identity primary key,
  post_id     bigint not null references public.posts(id) on delete cascade,
  author_id   uuid not null default auth.uid() references auth.users(id) on delete cascade,
  author_nick text not null default '',
  author_tag  text not null default '',
  body        text not null check (char_length(btrim(body)) between 1 and 1000),
  created_at  timestamptz not null default now()
);
create index if not exists comments_post_idx   on public.comments (post_id, created_at);
create index if not exists comments_author_idx on public.comments (author_id);

-- 4) 글쓴이 정보는 서버가 직접 채움(화면에서 조작 불가) + 도배 방지 ----
create or replace function public.board_set_author()
returns trigger
language plpgsql security definer
set search_path = ''
as $$
declare
  meta   jsonb;
  em     text;
  s      text;
  recent int;
begin
  if auth.uid() is null then
    raise exception '로그인이 필요합니다';
  end if;

  select email, raw_user_meta_data into em, meta from auth.users where id = auth.uid();
  -- 학번은 사용자가 고칠 수 있는 메타데이터가 아니라 로그인 주소(학번@student.mathdaeguk.kr)에서 읽음
  s := case when em like '%@student.mathdaeguk.kr' then split_part(em, '@', 1) else '' end;

  new.author_id   := auth.uid();
  new.author_nick := left(coalesce(nullif(btrim(meta->>'nick'), ''), '익명'), 20);
  new.author_tag  := case
                       when length(s) >= 6 then left(s, 4) || repeat('*', length(s) - 6) || right(s, 2)
                       when length(s) > 0  then left(s, 1) || '**'
                       else ''
                     end;
  new.created_at  := now();

  if tg_table_name = 'posts' then
    new.updated_at := now();
    select count(*) into recent from public.posts
     where author_id = auth.uid() and created_at > now() - interval '20 seconds';
  else
    select count(*) into recent from public.comments
     where author_id = auth.uid() and created_at > now() - interval '5 seconds';
  end if;
  if recent > 0 then
    raise exception '너무 빨리 쓰고 있어요. 잠시 후 다시 시도해 주세요.';
  end if;

  return new;
end;
$$;

-- 글을 고칠 때 글쓴이·작성 시각은 바꿀 수 없게
create or replace function public.board_keep_author()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.author_id   := old.author_id;
  new.author_nick := old.author_nick;
  new.author_tag  := old.author_tag;
  new.created_at  := old.created_at;
  new.updated_at  := now();
  return new;
end;
$$;

drop trigger if exists posts_set_author on public.posts;
create trigger posts_set_author before insert on public.posts
  for each row execute function public.board_set_author();

drop trigger if exists posts_keep_author on public.posts;
create trigger posts_keep_author before update on public.posts
  for each row execute function public.board_keep_author();

drop trigger if exists comments_set_author on public.comments;
create trigger comments_set_author before insert on public.comments
  for each row execute function public.board_set_author();

-- 5) 접근 규칙 (RLS) ------------------------------------------
alter table public.board_admins enable row level security;
alter table public.posts        enable row level security;
alter table public.comments     enable row level security;

drop policy if exists "관리자 본인 확인" on public.board_admins;
create policy "관리자 본인 확인" on public.board_admins
  for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists "로그인하면 글 읽기" on public.posts;
create policy "로그인하면 글 읽기" on public.posts
  for select to authenticated using (true);

drop policy if exists "본인 이름으로 글쓰기" on public.posts;
create policy "본인 이름으로 글쓰기" on public.posts
  for insert to authenticated
  with check (author_id = (select auth.uid()) and (category <> '공지' or public.is_board_admin()));

drop policy if exists "본인 글만 고치기" on public.posts;
create policy "본인 글만 고치기" on public.posts
  for update to authenticated
  using (author_id = (select auth.uid()))
  with check (category <> '공지' or public.is_board_admin());

drop policy if exists "본인 글 또는 관리자가 지우기" on public.posts;
create policy "본인 글 또는 관리자가 지우기" on public.posts
  for delete to authenticated
  using (author_id = (select auth.uid()) or public.is_board_admin());

drop policy if exists "로그인하면 댓글 읽기" on public.comments;
create policy "로그인하면 댓글 읽기" on public.comments
  for select to authenticated using (true);

drop policy if exists "본인 이름으로 댓글쓰기" on public.comments;
create policy "본인 이름으로 댓글쓰기" on public.comments
  for insert to authenticated with check (author_id = (select auth.uid()));

drop policy if exists "본인 댓글 또는 관리자가 지우기" on public.comments;
create policy "본인 댓글 또는 관리자가 지우기" on public.comments
  for delete to authenticated
  using (author_id = (select auth.uid()) or public.is_board_admin());

-- 6) 권한: 로그인하지 않은 사람(anon)은 아무것도 못 함 -----------
revoke all on public.posts, public.comments, public.board_admins from anon;
grant select, insert, update, delete on public.posts    to authenticated;
grant select, insert, delete         on public.comments to authenticated;
grant select                         on public.board_admins to authenticated;
revoke execute on function public.is_board_admin() from anon;

-- ============================================================
--  (선택) 관리자 지정: 아래 줄의 20251234 를 관리자 학번으로 바꾸고,
--  맨 앞의 -- 두 개를 지운 뒤 이 줄만 선택해서 Run 하세요.
--  관리자는 '공지' 글을 쓰고, 다른 사람의 글·댓글을 지울 수 있습니다.
-- ============================================================
-- insert into public.board_admins (user_id) select id from auth.users where email = '20251234@student.mathdaeguk.kr' on conflict do nothing;
