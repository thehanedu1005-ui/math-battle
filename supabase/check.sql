-- 점검용: SQL Editor에 붙여넣고 Run. 아무것도 바꾸지 않고 보여 주기만 합니다.

-- 1) public 스키마의 모든 표와 RLS(규칙) 상태. rls_켜짐 이 false 인 줄이 있으면 위험!
select c.relname as 표, c.relrowsecurity as rls_켜짐,
       (select count(*) from pg_policies p where p.schemaname = 'public' and p.tablename = c.relname) as 규칙_수
from pg_class c join pg_namespace n on n.oid = c.relnamespace
where n.nspname = 'public' and c.relkind in ('r', 'p')
order by rls_켜짐, 표;
