import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";

/** Formulario de la consulta pública: lleva a `/r?n=…`. */
export function ConsultaRadicadoForm({ inicial = "" }: { inicial?: string }) {
  return (
    <form className="flex flex-col gap-3" action="/r">
      <label htmlFor="n" className="text-sm font-medium">
        Número de radicado
      </label>
      <Input
        id="n"
        name="n"
        required
        autoComplete="off"
        spellCheck={false}
        defaultValue={inicial}
        placeholder="E-1011-2026-0001-K7QP"
        className="h-11 min-w-0 font-mono uppercase"
      />
      <Button type="submit" variant="outline" className="h-11 rounded-full">
        Consultar
      </Button>
    </form>
  );
}
