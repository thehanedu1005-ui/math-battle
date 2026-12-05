-- ============================================================
--  수학 대국 실시간 대전·채팅 (GitHub Pages 등 claude.ai 밖에서 쓸 때)
--  Supabase 대시보드 → SQL Editor → New query 에 전부 붙여넣고 Run
--  여러 번 실행해도 안전합니다.
--
--  사이트는 이름이 mb- 로 시작하는 "비공개(private) 채널"을 씁니다.
--  비공개 채널은 아래 규칙을 통과한 사람만 들어올 수 있어서,
--  로그인한 학생만 대전 상대 찾기·대전·채팅을 할 수 있습니다.
-- ============================================================

alter table realtime.messages enable row level security;

-- 로그인한 사람만 mb- 채널의 메시지(채팅)와 접속 상태(대전 진행 상황)를 받기
drop policy if exists "수학대국 실시간 받기" on realtime.messages;
create policy "수학대국 실시간 받기" on realtime.messages
  for select to authenticated
  using (
    (select realtime.topic()) like 'mb-%'
    and realtime.messages.extension in ('broadcast', 'presence')
  );

-- 로그인한 사람만 mb- 채널에 메시지를 보내고 접속 상태를 알리기
drop policy if exists "수학대국 실시간 보내기" on realtime.messages;
create policy "수학대국 실시간 보내기" on realtime.messages
  for insert to authenticated
  with check (
    (select realtime.topic()) like 'mb-%'
    and realtime.messages.extension in ('broadcast', 'presence')
  );
