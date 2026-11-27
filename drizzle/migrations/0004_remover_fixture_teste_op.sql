ALTER TABLE public.ordens_producao DISABLE TRIGGER ordens_baixa_conclusao;
ALTER TABLE public.ordem_itens DISABLE TRIGGER ordem_itens_proteger_conclusao;
DELETE FROM public.historico_eventos WHERE entidade_id IN ('a6c1b348-6801-492f-a9fa-477a422f67e5'::uuid,'a957e118-07da-4d36-a322-75dacd30d9d5'::uuid) OR detalhes->>'ordem_id'='a957e118-07da-4d36-a322-75dacd30d9d5';
DELETE FROM public.movimentacoes_estoque WHERE item_id='a6c1b348-6801-492f-a9fa-477a422f67e5';
DELETE FROM public.ordem_itens WHERE ordem_id='a957e118-07da-4d36-a322-75dacd30d9d5';
DELETE FROM public.ordens_producao WHERE id='a957e118-07da-4d36-a322-75dacd30d9d5';
DELETE FROM public.itens WHERE id='a6c1b348-6801-492f-a9fa-477a422f67e5';
ALTER TABLE public.ordens_producao ENABLE TRIGGER ordens_baixa_conclusao;
ALTER TABLE public.ordem_itens ENABLE TRIGGER ordem_itens_proteger_conclusao;