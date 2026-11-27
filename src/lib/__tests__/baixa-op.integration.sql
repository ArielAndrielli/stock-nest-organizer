-- Run as a privileged test transaction with qa.actor_id set to an authorized user UUID.
-- Every test row is rolled back; no production stock is touched.
DO $$
DECLARE actor uuid := current_setting('qa.actor_id')::uuid;
 item_a uuid; item_b uuid; op uuid; failed boolean;
BEGIN
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 INSERT INTO public.itens(codigo_interno,referencia,descricao) VALUES(-990001,'QA-OP','Teste transacional OP') RETURNING id INTO item_a;
 INSERT INTO public.itens(codigo_interno,referencia,descricao) VALUES(-990002,'QA-OP','Teste saldo insuficiente') RETURNING id INTO item_b;
 PERFORM public.definir_saldo_inicial(item_a,10,'Teste transacional de baixa por OP');
 INSERT INTO public.ordens_producao(numero,referencia,descricao,quantidade) VALUES('QA-TRANSACAO','QA','Teste baixa',100) RETURNING id INTO op;
 INSERT INTO public.ordem_itens(ordem_id,item_id,tipo_material,quantidade) VALUES(op,item_a,'cartao',3),(op,item_a,'embalagem',2);
 -- Earlier statuses do not withdraw stock.
 UPDATE public.ordens_producao SET status='separacao_concluida' WHERE id=op;
 IF (SELECT saldo_atual FROM public.itens WHERE id=item_a)<>10 THEN RAISE EXCEPTION 'TEST: early withdrawal'; END IF;
 -- Insufficient stock in any material rolls the whole completion back.
 INSERT INTO public.ordem_itens(ordem_id,item_id,tipo_material,quantidade) VALUES(op,item_b,'caixa',1);
 failed:=false;
 BEGIN UPDATE public.ordens_producao SET status='concluido' WHERE id=op; EXCEPTION WHEN OTHERS THEN failed:=true; END;
 IF NOT failed OR (SELECT saldo_atual FROM public.itens WHERE id=item_a)<>10 OR EXISTS(SELECT 1 FROM public.movimentacoes_estoque WHERE ordem_id=op) OR (SELECT status FROM public.ordens_producao WHERE id=op)<>'separacao_concluida' THEN RAISE EXCEPTION 'TEST: non-atomic insufficient-stock rejection'; END IF;
 DELETE FROM public.ordem_itens WHERE ordem_id=op AND item_id=item_b;
 -- Unlinked materials cannot be concluded.
 INSERT INTO public.ordem_itens(ordem_id,tipo_material,quantidade) VALUES(op,'caixa',1);
 failed:=false;
 BEGIN UPDATE public.ordens_producao SET status='concluido' WHERE id=op; EXCEPTION WHEN OTHERS THEN failed:=true; END;
 IF NOT failed THEN RAISE EXCEPTION 'TEST: accepted unlinked material'; END IF;
 DELETE FROM public.ordem_itens WHERE ordem_id=op AND item_id IS NULL;
 -- Permission is checked inside the database, not just in the interface.
 PERFORM set_config('request.jwt.claim.sub','',true);
 failed:=false;
 BEGIN UPDATE public.ordens_producao SET status='concluido' WHERE id=op; EXCEPTION WHEN OTHERS THEN failed:=true; END;
 IF NOT failed THEN RAISE EXCEPTION 'TEST: accepted unauthenticated completion'; END IF;
 PERFORM set_config('request.jwt.claim.sub',actor::text,true);
 -- Completion consumes saved TOTALS: 3+2, not 100 times those quantities.
 UPDATE public.ordens_producao SET status='concluido' WHERE id=op;
 IF (SELECT saldo_atual FROM public.itens WHERE id=item_a)<>5 OR (SELECT estoque_baixado_em FROM public.ordens_producao WHERE id=op) IS NULL THEN RAISE EXCEPTION 'TEST: wrong final balance'; END IF;
 IF (SELECT count(*) FROM public.movimentacoes_estoque WHERE ordem_id=op AND tipo='baixa_op' AND quantidade=-5 AND saldo_anterior=10 AND saldo_posterior=5 AND usuario_id=actor)<>1 THEN RAISE EXCEPTION 'TEST: wrong movement'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.historico_eventos WHERE acao='baixa_op' AND entidade_id=item_a AND detalhes->>'ordem_id'=op::text) THEN RAISE EXCEPTION 'TEST: missing audit'; END IF;
 -- Retrying completion is a no-op.
 UPDATE public.ordens_producao SET status='concluido' WHERE id=op;
 IF (SELECT saldo_atual FROM public.itens WHERE id=item_a)<>5 OR (SELECT count(*) FROM public.movimentacoes_estoque WHERE ordem_id=op)<>1 THEN RAISE EXCEPTION 'TEST: duplicate withdrawal'; END IF;
 failed:=false;
 BEGIN UPDATE public.ordens_producao SET status='em_separacao' WHERE id=op; EXCEPTION WHEN OTHERS THEN failed:=true; END;
 IF NOT failed THEN RAISE EXCEPTION 'TEST: reopened completed order'; END IF;
 failed:=false;
 BEGIN UPDATE public.ordem_itens SET quantidade=9 WHERE ordem_id=op; EXCEPTION WHEN OTHERS THEN failed:=true; END;
 IF NOT failed THEN RAISE EXCEPTION 'TEST: changed completed materials'; END IF;
 -- Roll back test fixtures even when all assertions succeed.
 RAISE EXCEPTION 'BAIXA_OP_TESTS_PASSED';
EXCEPTION WHEN OTHERS THEN
 IF SQLERRM='BAIXA_OP_TESTS_PASSED' THEN RAISE NOTICE 'All OP stock integration tests passed; fixtures rolled back'; ELSE RAISE; END IF;
END $$;