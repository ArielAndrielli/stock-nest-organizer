ALTER TABLE public.ordens_producao ADD COLUMN estoque_baixado_em timestamptz;
ALTER TABLE public.movimentacoes_estoque ADD COLUMN ordem_id uuid REFERENCES public.ordens_producao(id);
ALTER TABLE public.movimentacoes_estoque DROP CONSTRAINT movimentacoes_estoque_tipo_check;
ALTER TABLE public.movimentacoes_estoque ADD CONSTRAINT movimentacoes_estoque_tipo_check CHECK (tipo IN ('entrada_nf','saldo_inicial','baixa_avulsa','baixa_op'));
CREATE UNIQUE INDEX movimentacoes_baixa_op_unica ON public.movimentacoes_estoque(ordem_id,item_id) WHERE tipo='baixa_op';
COMMENT ON COLUMN public.ordens_producao.estoque_baixado_em IS 'Conclusão com baixa auditada. NULL em ordens antigas: não houve baixa retroativa.';
CREATE OR REPLACE FUNCTION public.baixar_estoque_conclusao_op() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE material record; it record; mov_id uuid; flag_anterior text;
BEGIN
 IF TG_OP='INSERT' THEN
   IF NEW.status='concluido' OR NEW.estoque_baixado_em IS NOT NULL THEN RAISE EXCEPTION 'Crie a ordem antes de concluir e baixar seus materiais'; END IF;
   RETURN NEW;
 END IF;
 IF TG_OP='DELETE' THEN
   IF OLD.status='concluido' OR OLD.estoque_baixado_em IS NOT NULL THEN RAISE EXCEPTION 'Ordens concluídas não podem ser excluídas'; END IF;
   RETURN OLD;
 END IF;
 IF NEW.estoque_baixado_em IS DISTINCT FROM OLD.estoque_baixado_em THEN RAISE EXCEPTION 'A data da baixa é controlada pelo estoque'; END IF;
 IF OLD.status='concluido' OR OLD.estoque_baixado_em IS NOT NULL THEN
   IF NEW.status IS DISTINCT FROM OLD.status OR NEW.quantidade IS DISTINCT FROM OLD.quantidade OR NEW.numero IS DISTINCT FROM OLD.numero OR NEW.referencia IS DISTINCT FROM OLD.referencia OR NEW.descricao IS DISTINCT FROM OLD.descricao THEN RAISE EXCEPTION 'Ordem concluída não pode ser reaberta ou ter seus dados de produção alterados'; END IF;
   RETURN NEW;
 END IF;
 IF NEW.status <> 'concluido' THEN RETURN NEW; END IF;
 IF auth.uid() IS NULL OR NOT public.pode_editar(auth.uid()) THEN RAISE EXCEPTION 'Sem permissão para concluir a ordem'; END IF;
 IF OLD.status='cancelado' THEN RAISE EXCEPTION 'Reabra a ordem cancelada antes de concluí-la'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.ordem_itens WHERE ordem_id=NEW.id) THEN RAISE EXCEPTION 'Adicione materiais antes de concluir a ordem'; END IF;
 IF EXISTS(SELECT 1 FROM public.ordem_itens WHERE ordem_id=NEW.id AND (item_id IS NULL OR quantidade IS NULL OR quantidade<=0 OR quantidade::text IN ('NaN','Infinity','-Infinity'))) THEN RAISE EXCEPTION 'Todos os materiais devem estar vinculados e ter quantidade positiva e finita'; END IF;
 -- Lock all inventory rows in deterministic order; parent row lock serializes material changes.
 PERFORM i.id FROM public.itens i WHERE i.id IN (SELECT item_id FROM public.ordem_itens WHERE ordem_id=NEW.id) ORDER BY i.id FOR UPDATE;
 FOR material IN SELECT item_id,sum(quantidade) AS quantidade FROM public.ordem_itens WHERE ordem_id=NEW.id GROUP BY item_id ORDER BY item_id LOOP
   SELECT * INTO it FROM public.itens WHERE id=material.item_id;
   IF NOT FOUND THEN RAISE EXCEPTION 'Material não encontrado'; END IF;
   IF material.quantidade::text IN ('NaN','Infinity','-Infinity') OR material.quantidade>it.saldo_atual THEN RAISE EXCEPTION 'Saldo insuficiente para o item %: disponível %, necessário %',it.codigo_interno,it.saldo_atual,material.quantidade; END IF;
   INSERT INTO public.movimentacoes_estoque(item_id,tipo,quantidade,saldo_anterior,saldo_posterior,saldo_anterior_conhecido,ordem_id,observacao,usuario_id)
   VALUES(it.id,'baixa_op',-material.quantidade,it.saldo_atual,it.saldo_atual-material.quantidade,it.saldo_conhecido,NEW.id,'Conclusão da OP '||NEW.numero,auth.uid()) RETURNING id INTO mov_id;
   flag_anterior:=coalesce(current_setting('app.saldo_rpc',true),'');
   PERFORM set_config('app.saldo_rpc','1',true);
   UPDATE public.itens SET saldo_atual=saldo_atual-material.quantidade WHERE id=it.id;
   PERFORM set_config('app.saldo_rpc',flag_anterior,true);
   INSERT INTO public.historico_eventos(usuario_id,usuario_email,acao,entidade,entidade_id,entidade_nome,detalhes)
   VALUES(auth.uid(),public.current_email(),'baixa_op','item',it.id,concat(it.codigo_interno,' · ',it.descricao),jsonb_build_object('ordem_id',NEW.id,'ordem_numero',NEW.numero,'quantidade',material.quantidade,'saldo_anterior',it.saldo_atual,'saldo_posterior',it.saldo_atual-material.quantidade,'saldo_conhecido',it.saldo_conhecido,'movimentacao_id',mov_id));
 END LOOP;
 NEW.estoque_baixado_em:=now();
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.baixar_estoque_conclusao_op() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER ordens_baixa_conclusao BEFORE INSERT OR UPDATE OR DELETE ON public.ordens_producao FOR EACH ROW EXECUTE FUNCTION public.baixar_estoque_conclusao_op();
CREATE OR REPLACE FUNCTION public.proteger_materiais_op_concluida() RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path=public AS $$
DECLARE op record; ids uuid[];
BEGIN
 IF TG_OP='INSERT' THEN ids:=ARRAY[NEW.ordem_id]; ELSIF TG_OP='DELETE' THEN ids:=ARRAY[OLD.ordem_id]; ELSE ids:=ARRAY[OLD.ordem_id,NEW.ordem_id]; END IF;
 FOR op IN SELECT id,status,estoque_baixado_em FROM public.ordens_producao WHERE id=ANY(ids) ORDER BY id FOR UPDATE LOOP
   IF op.status='concluido' OR op.estoque_baixado_em IS NOT NULL THEN RAISE EXCEPTION 'Materiais de ordem concluída não podem ser alterados'; END IF;
 END LOOP;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 RETURN NEW;
END $$;
REVOKE ALL ON FUNCTION public.proteger_materiais_op_concluida() FROM PUBLIC,anon,authenticated;
CREATE TRIGGER ordem_itens_proteger_conclusao BEFORE INSERT OR UPDATE OR DELETE ON public.ordem_itens FOR EACH ROW EXECUTE FUNCTION public.proteger_materiais_op_concluida();