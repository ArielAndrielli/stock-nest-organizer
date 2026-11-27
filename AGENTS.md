<!-- LOVABLE:BEGIN -->
> [!IMPORTANT]
> This project is connected to [Lovable](https://lovable.dev). Avoid rewriting
> published git history — force pushing, or rebasing/amending/squashing commits
> that are already pushed — as it rewrites history on Lovable's side and the
> user will likely lose their project history.
>
> Commits you push to the connected branch sync back to Lovable and show up in
> the editor, so keep the branch in a working state.
<!-- LOVABLE:END -->
- Stock balance changes only through audited DB functions (confirmar_nota_entrada, definir_saldo_inicial, registrar_baixa_avulsa, baixar_estoque_conclusao_op); a trigger blocks direct edits to itens.saldo_atual to preserve the movement audit trail.
- Manual stock withdrawals use a row-locked, idempotent RPC with server-checked editor permission; keep the declared responsible person separate from the authenticated actor for accountability.
- OP completion uses a database trigger on every status-write path, locks stock rows in ID order, aggregates saved total material quantities, and freezes completed orders/materials to prevent double withdrawals; legacy completed orders are never backfilled.
