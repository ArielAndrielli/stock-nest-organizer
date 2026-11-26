ALTER TABLE public.movimentacoes_estoque ADD COLUMN responsavel text, ADD COLUMN solicitacao_id uuid;
CREATE UNIQUE INDEX movimentacoes_estoque_solicitacao ON public.movimentacoes_estoque(solicitacao_id) WHERE solicitacao_id IS NOT NULL;
ALTER TABLE public.movimentacoes_estoque DROP CONSTRAINT movimentacoes_estoque_tipo_check;
ALTER TABLE public.movimentacoes_estoque ADD CONSTRAINT movimentacoes_estoque_tipo_check CHECK (tipo IN ('entrada_nf', 'saldo_inicial', 'baixa_avulsa'));
CREATE OR REPLACE FUNCTION public.registrar_baixa_avulsa(_item_id uuid, _quantidade numeric, _motivo text, _responsavel text, _solicitacao_id uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = public AS $$
DECLARE it record; anterior record; mov_id uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.pode_editar(auth.uid()) THEN RAISE EXCEPTION 'Sem permissão para registrar baixa'; END IF;
  IF _quantidade IS NULL OR _quantidade::text IN ('NaN','Infinity','-Infinity') OR _quantidade <= 0 THEN RAISE EXCEPTION 'A quantidade deve ser positiva e finita'; END IF;
  IF coalesce(btrim(_motivo),'') = '' OR length(_motivo) > 1000 THEN RAISE EXCEPTION 'Informe um motivo de até 1000 caracteres'; END IF;
  IF coalesce(btrim(_responsavel),'') = '' OR length(_responsavel) > 200 THEN RAISE EXCEPTION 'Informe o responsável (até 200 caracteres)'; END IF;
  IF _solicitacao_id IS NULL THEN RAISE EXCEPTION 'Identificador da solicitação obrigatório'; END IF;
  PERFORM pg_advisory_xact_lock(hashtextextended(_solicitacao_id::text, 0));
  SELECT * INTO anterior FROM public.movimentacoes_estoque WHERE solicitacao_id = _solicitacao_id;
  IF FOUND THEN
    IF anterior.usuario_id IS DISTINCT FROM auth.uid() OR anterior.item_id IS DISTINCT FROM _item_id OR anterior.quantidade IS DISTINCT FROM -_quantidade OR anterior.observacao IS DISTINCT FROM btrim(_motivo) OR anterior.responsavel IS DISTINCT FROM btrim(_responsavel) THEN RAISE EXCEPTION 'Solicitação já utilizada com outros dados'; END IF;
    RETURN jsonb_build_object('movimentacao_id', anterior.id, 'saldo_posterior', anterior.saldo_posterior);
  END IF;
  SELECT id, codigo_interno, descricao, saldo_atual, saldo_conhecido INTO it FROM public.itens WHERE id = _item_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Item não encontrado'; END IF;
  IF _quantidade > it.saldo_atual THEN RAISE EXCEPTION 'Quantidade maior que o saldo operacional disponível (%)', it.saldo_atual; END IF;
  INSERT INTO public.movimentacoes_estoque(item_id, tipo, quantidade, saldo_anterior, saldo_posterior, saldo_anterior_conhecido, observacao, responsavel, usuario_id, solicitacao_id)
    VALUES (it.id, 'baixa_avulsa', -_quantidade, it.saldo_atual, it.saldo_atual - _quantidade, it.saldo_conhecido, btrim(_motivo), btrim(_responsavel), auth.uid(), _solicitacao_id) RETURNING id INTO mov_id;
  PERFORM set_config('app.saldo_rpc', '1', true);
  UPDATE public.itens SET saldo_atual = saldo_atual - _quantidade WHERE id = it.id;
  PERFORM set_config('app.saldo_rpc', '', true);
  INSERT INTO public.historico_eventos(usuario_id, usuario_email, acao, entidade, entidade_id, entidade_nome, detalhes)
    VALUES (auth.uid(), public.current_email(), 'baixa_avulsa', 'item', it.id, concat(it.codigo_interno, ' · ', it.descricao), jsonb_build_object('quantidade', _quantidade, 'motivo', btrim(_motivo), 'responsavel', btrim(_responsavel), 'saldo_anterior', it.saldo_atual, 'saldo_posterior', it.saldo_atual - _quantidade, 'saldo_conhecido', it.saldo_conhecido, 'movimentacao_id', mov_id));
  RETURN jsonb_build_object('movimentacao_id', mov_id, 'saldo_posterior', it.saldo_atual - _quantidade);
END $$;
REVOKE ALL ON FUNCTION public.registrar_baixa_avulsa(uuid, numeric, text, text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.registrar_baixa_avulsa(uuid, numeric, text, text, uuid) TO authenticated;
CREATE OR REPLACE FUNCTION public.proteger_saldo_item() RETURNS trigger LANGUAGE plpgsql SET search_path = public AS $$
BEGIN
 IF (NEW.saldo_atual IS DISTINCT FROM OLD.saldo_atual OR NEW.saldo_conhecido IS DISTINCT FROM OLD.saldo_conhecido) AND coalesce(current_setting('app.saldo_rpc', true), '') <> '1' THEN
 RAISE EXCEPTION 'O saldo só pode ser alterado por operações auditadas de estoque';
 END IF;
 RETURN NEW;
END $$;