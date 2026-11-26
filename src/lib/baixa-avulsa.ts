import { supabase } from "@/integrations/supabase/client";

export function validarBaixa(quantidade: number, motivo: string, responsavel: string, saldo: number): string | null {
  if (!Number.isFinite(quantidade) || quantidade <= 0) return "Informe uma quantidade maior que zero.";
  if (quantidade > saldo) return "Quantidade maior que o saldo operacional disponível.";
  if (!motivo.trim() || motivo.length > 1000) return "Informe um motivo de até 1000 caracteres.";
  if (!responsavel.trim() || responsavel.length > 200) return "Informe o responsável (até 200 caracteres).";
  return null;
}

export async function registrarBaixa(itemId: string, quantidade: number, motivo: string, responsavel: string, solicitacaoId: string) {
  const { data, error } = await supabase.rpc("registrar_baixa_avulsa", {
    _item_id: itemId, _quantidade: quantidade, _motivo: motivo,
    _responsavel: responsavel, _solicitacao_id: solicitacaoId,
  });
  if (error) throw error;
  return data;
}