import { describe, expect, it, vi } from "vitest";

vi.mock("@/integrations/supabase/client", () => ({ supabase: { rpc: vi.fn() } }));
import { validarBaixa } from "../baixa-avulsa";

describe("baixa manual", () => {
  it("aceita quantidade positiva com motivo e responsável", () => {
    expect(validarBaixa(2.5, "Consumo interno", "Ariel", 10)).toBeNull();
  });
  it("exige quantidade positiva e finita", () => {
    for (const qtd of [0, -1, NaN, Infinity]) expect(validarBaixa(qtd, "Consumo", "Ariel", 10)).not.toBeNull();
  });
  it("exige motivo", () => {
    expect(validarBaixa(1, "  ", "Ariel", 10)).not.toBeNull();
  });
  it("exige responsável", () => {
    expect(validarBaixa(1, "Consumo", "  ", 10)).not.toBeNull();
  });
  it("impede baixa maior que o saldo operacional", () => {
    expect(validarBaixa(11, "Consumo", "Ariel", 10)).not.toBeNull();
    expect(validarBaixa(10, "Consumo", "Ariel", 10)).toBeNull();
  });
});