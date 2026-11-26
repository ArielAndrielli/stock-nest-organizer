import { useRef, useState } from "react";
import { useQuery, useQueryClient } from "@tanstack/react-query";
import { toast } from "sonner";
import { useAuth } from "@/hooks/use-auth";
import { itemPorId } from "@/lib/pre-entrada";
import { registrarBaixa, validarBaixa } from "@/lib/baixa-avulsa";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from "@/components/ui/dialog";

export function BaixaAvulsaDialog({ itemId, onClose }: { itemId: string; onClose: () => void }) {
  const { user } = useAuth();
  const qc = useQueryClient();
  const { data: item, isPending, isError, refetch } = useQuery({ queryKey: ["saldo-item", itemId], queryFn: () => itemPorId(itemId), staleTime: 0 });
  const [quantidade, setQuantidade] = useState("");
  const [motivo, setMotivo] = useState("");
  const [responsavel, setResponsavel] = useState<string | null>(null);
  const [enviando, setEnviando] = useState(false);
  const [erro, setErro] = useState<string | null>(null);
  const trava = useRef(false);
  // Reuse the same request identifier for network retries of the same payload.
  const tentativa = useRef<{ payload: string; id: string } | null>(null);
  const nomeResponsavel = responsavel ?? user?.email ?? "";
  const saldo = Number(item?.saldo_atual ?? 0);
  const qtd = Number(quantidade);
  const problema = validarBaixa(qtd, motivo, nomeResponsavel, saldo);

  async function confirmar(event: React.FormEvent) {
    event.preventDefault();
    if (!item || problema || trava.current) return;
    trava.current = true;
    setEnviando(true);
    setErro(null);
    const payload = JSON.stringify([itemId, qtd, motivo, nomeResponsavel]);
    if (tentativa.current?.payload !== payload) tentativa.current = { payload, id: crypto.randomUUID() };
    try {
      await registrarBaixa(itemId, qtd, motivo, nomeResponsavel, tentativa.current.id);
      await Promise.all(["itens", "saldo-item", "historico", "kpis-estoque", "movimentacoes-estoque", "notas-entrada"].map((key) => qc.invalidateQueries({ queryKey: [key] })));
      toast.success("Baixa registrada no estoque e no histórico.");
      onClose();
    } catch (e) {
      setErro(e instanceof Error ? e.message : (e as { message?: string })?.message ?? "Não foi possível registrar a baixa.");
      void refetch();
    } finally {
      trava.current = false;
      setEnviando(false);
    }
  }

  return (
    <Dialog open onOpenChange={(open) => { if (!open && !trava.current) onClose(); }}>
      <DialogContent className="max-h-[90dvh] overflow-y-auto sm:max-w-lg" onInteractOutside={(e) => { if (enviando) e.preventDefault(); }}>
        <DialogHeader>
          <DialogTitle>Baixa avulsa</DialogTitle>
          <DialogDescription>{item ? `${item.codigo_interno} · ${item.descricao || item.referencia || "Item"}` : "Carregando item…"}</DialogDescription>
        </DialogHeader>
        {isPending ? <p role="status">Carregando saldo…</p> : isError ? <div role="alert"><p>Não foi possível carregar o saldo.</p><Button variant="outline" onClick={() => void refetch()}>Tentar novamente</Button></div> : (
          <form onSubmit={confirmar} className="space-y-4">
            <div className="border-b pb-3 text-sm">
              <p>Saldo operacional disponível: <strong>{saldo.toLocaleString("pt-BR")} {item?.unidade_medida}</strong></p>
              {!item?.saldo_conhecido && <p className="mt-1 text-muted-foreground">Saldo físico não informado. O saldo operacional considera apenas os registros do sistema.</p>}
            </div>
            <div className="space-y-2"><Label htmlFor="baixa-quantidade">Quantidade</Label><Input id="baixa-quantidade" type="number" inputMode="decimal" min="0" step="any" required value={quantidade} disabled={enviando} onChange={(e) => setQuantidade(e.target.value)} /></div>
            <div className="space-y-2"><Label htmlFor="baixa-motivo">Motivo</Label><Textarea id="baixa-motivo" maxLength={1000} required value={motivo} disabled={enviando} onChange={(e) => setMotivo(e.target.value)} /></div>
            <div className="space-y-2"><Label htmlFor="baixa-responsavel">Responsável</Label><Input id="baixa-responsavel" maxLength={200} required value={nomeResponsavel} disabled={enviando} onChange={(e) => setResponsavel(e.target.value)} /></div>
            {!problema && <p className="text-sm">Saldo operacional após a baixa: <strong>{(saldo - qtd).toLocaleString("pt-BR")} {item?.unidade_medida}</strong></p>}
            {quantidade && problema && <p className="text-sm text-muted-foreground">{problema}</p>}
            {erro && <p role="alert" className="text-sm text-destructive">{erro}</p>}
            <DialogFooter className="gap-2"><Button type="button" variant="outline" disabled={enviando} onClick={onClose}>Cancelar</Button><Button type="submit" disabled={enviando || !!problema}>{enviando ? "Registrando…" : "Confirmar baixa"}</Button></DialogFooter>
          </form>
        )}
      </DialogContent>
    </Dialog>
  );
}