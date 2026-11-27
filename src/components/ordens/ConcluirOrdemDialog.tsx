import { useState } from "react";
import { toast } from "sonner";
import { Button } from "@/components/ui/button";
import { AlertDialog, AlertDialogContent, AlertDialogHeader, AlertDialogTitle, AlertDialogDescription, AlertDialogFooter, AlertDialogCancel } from "@/components/ui/alert-dialog";
import { useAtualizarStatus, type Ordem } from "@/lib/ordens";

export function ConcluirOrdemDialog({ ordem, onClose }: { ordem: Ordem | null; onClose: () => void }) {
  const concluir = useAtualizarStatus();
  const [enviando, setEnviando] = useState(false);
  const materiais = ordem?.ordem_itens ?? [];
  const invalida = materiais.length === 0 || materiais.some(m => !m.item_id || !Number.isFinite(Number(m.quantidade)) || Number(m.quantidade) <= 0);
  const confirmar = async () => {
    if (!ordem || enviando) return;
    setEnviando(true);
    try {
      await concluir.mutateAsync({ id: ordem.id, status: "concluido" });
      toast.success("Ordem concluída e materiais baixados do estoque.");
      onClose();
    } catch (error) {
      toast.error((error as Error).message);
    } finally {
      setEnviando(false);
    }
  };
  return <AlertDialog open={Boolean(ordem)} onOpenChange={open => { if (!open && !enviando) onClose(); }}>
    <AlertDialogContent>
      <AlertDialogHeader>
        <AlertDialogTitle>Concluir {ordem?.numero}?</AlertDialogTitle>
        <AlertDialogDescription>As quantidades totais abaixo serão baixadas do saldo operacional. A ordem não poderá ser reaberta nem seus materiais alterados. Saldo insuficiente impede toda a conclusão.</AlertDialogDescription>
      </AlertDialogHeader>
      <ul className="max-h-64 overflow-auto divide-y text-sm">
        {materiais.map(m => <li key={m.id} className="flex justify-between gap-4 py-2"><span>{m.referencia} · {m.descricao || "Material sem descrição"}</span><span className="shrink-0 tabular-nums">{Number(m.quantidade).toLocaleString("pt-BR")}</span></li>)}
      </ul>
      {invalida && <p className="text-sm text-destructive">Adicione materiais vinculados com quantidades positivas antes de concluir.</p>}
      <AlertDialogFooter>
        <AlertDialogCancel disabled={enviando}>Cancelar</AlertDialogCancel>
        <Button onClick={confirmar} disabled={enviando || invalida}>{enviando ? "Concluindo…" : "Concluir e baixar estoque"}</Button>
      </AlertDialogFooter>
    </AlertDialogContent>
  </AlertDialog>;
}