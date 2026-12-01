-- Cadastro dos membros do G7 (rodar DEPOIS de criar os usuários em Authentication > Users).
-- Troque os e-mails pelos reais. Quem não estiver aqui não vê nada no painel (RLS).
insert into public.membros (user_id, nome, pode_comandar)
select id, split_part(email, '@', 1), true
from auth.users
where email in ('integrante1@exemplo.com', 'integrante2@exemplo.com', 'integrante3@exemplo.com')
on conflict (user_id) do nothing;

-- Professor/avaliador só visualiza:
-- insert into public.membros (user_id, nome, pode_comandar)
-- select id, 'Professor', false from auth.users where email = 'professor@exemplo.com';
