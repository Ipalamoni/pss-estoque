-- =====================================================================
-- Artas · IMPRESSÃO DIGITAL DA SEGURANÇA DO BANCO (só lê; não muda nada)
-- Usada no backup: roda no banco de produção (referência gravada no zip) e no banco reconstruído; as duas têm que
-- ser IGUAIS. Cobre: cada função (security definer, search_path, quem pode executar, conteúdo), cada tabela (RLS
-- ligado e o que sem login / logado pode fazer direto), cada regra de acesso (RLS: comando, papéis, condição), cada
-- gatilho (travas de não apagar, auditoria, padronização de nomes...), o que entra no tempo real e os esquemas
-- privados. Objetos de extensões ficam de fora.
-- =====================================================================
select json_build_object(
  'funcoes', (select json_agg(x order by x->>'f') from (
      select json_build_object(
        'f', p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')',
        'definer', p.prosecdef,
        'config', coalesce(array_to_string(p.proconfig, ';'), ''),
        'anon', has_function_privilege('anon', p.oid, 'execute'),
        'logado', has_function_privilege('authenticated', p.oid, 'execute'),
        'conteudo', md5(regexp_replace(p.prosrc, '\s+', ' ', 'g'))) x
      from pg_proc p join pg_namespace n on n.oid = p.pronamespace
     where n.nspname = 'public' and not exists (select 1 from pg_depend d where d.objid = p.oid and d.deptype = 'e')) f),
  'tabelas', (select json_agg(x order by x->>'t') from (
      select json_build_object('t', c.relname, 'rls', c.relrowsecurity,
        'anon', concat_ws(',', case when has_table_privilege('anon', c.oid, 'select') then 'select' end,
                               case when has_table_privilege('anon', c.oid, 'insert') then 'insert' end,
                               case when has_table_privilege('anon', c.oid, 'update') then 'update' end,
                               case when has_table_privilege('anon', c.oid, 'delete') then 'delete' end),
        'logado', concat_ws(',', case when has_table_privilege('authenticated', c.oid, 'select') then 'select' end,
                                 case when has_table_privilege('authenticated', c.oid, 'insert') then 'insert' end,
                                 case when has_table_privilege('authenticated', c.oid, 'update') then 'update' end,
                                 case when has_table_privilege('authenticated', c.oid, 'delete') then 'delete' end)) x
      from pg_class c join pg_namespace n on n.oid = c.relnamespace where n.nspname = 'public' and c.relkind = 'r') t),
  'regras_rls', (select json_agg(x order by x->>'r') from (
      select json_build_object('r', tablename || '.' || policyname, 'cmd', cmd, 'papeis', array_to_string(roles, ','),
        'permissiva', permissive, 'usando', md5(coalesce(regexp_replace(qual, '\s+', ' ', 'g'), '')),
        'checando', md5(coalesce(regexp_replace(with_check, '\s+', ' ', 'g'), ''))) x
      from pg_policies where schemaname = 'public') r),
  'gatilhos', (select json_agg(x order by x->>'g') from (
      select json_build_object('g', c.relname || '.' || t.tgname, 'funcao', p.proname, 'ligado', t.tgenabled) x
      from pg_trigger t join pg_class c on c.oid = t.tgrelid join pg_namespace n on n.oid = c.relnamespace
      join pg_proc p on p.oid = t.tgfoid where n.nspname = 'public' and not t.tgisinternal) g),
  'tempo_real', (select json_agg(tablename order by tablename) from pg_publication_tables where pubname = 'supabase_realtime' and schemaname = 'public'),
  'esquemas_privados', (select json_agg(json_build_object('s', nspname, 'anon_usa', has_schema_privilege('anon', oid, 'usage'), 'logado_usa', has_schema_privilege('authenticated', oid, 'usage')) order by nspname)
      from pg_namespace where nspname in ('demo_base'))
) v;
