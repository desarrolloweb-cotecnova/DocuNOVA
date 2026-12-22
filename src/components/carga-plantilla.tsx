"use client";

import { useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { FileUp } from "lucide-react";
import { Button } from "@/components/ui/button";
import { EXTENSIONES_POR_TIPO } from "@/lib/formularios";
import { subirADrive } from "@/components/carga-registro";
import {
  prepararCargaPlantilla,
  registrarPlantilla,
} from "@/app/(app)/documentos/actions";

const ACCEPT = EXTENSIONES_POR_TIPO.formato.map((e) => `.${e}`).join(",");

/** Botón para subir (o reemplazar) la plantilla de un documento tipo formato. */
export function CargaPlantilla({
  documentoId,
  tienePlantilla,
}: {
  documentoId: string;
  tienePlantilla: boolean;
}) {
  const router = useRouter();
  const input = useRef<HTMLInputElement>(null);
  const [texto, setTexto] = useState<string | null>(null);
  const [error, setError] = useState(false);

  async function cargar(archivo: File) {
    setError(false);
    setTexto("Subiendo… 0%");
    try {
      const destino = await prepararCargaPlantilla({
        documentoId,
        nombre: archivo.name,
        tipo: archivo.type,
        tamano: archivo.size,
      });
      if (!destino.ok) throw new Error(destino.mensaje);
      const id = await subirADrive(destino.uploadUrl, archivo, (p) =>
        setTexto(`Subiendo… ${p}%`),
      );
      if (!id)
        throw new Error("Drive no devolvió el identificador del archivo.");
      const datos = new FormData();
      datos.set("documento_id", documentoId);
      datos.set("drive_file_id", id);
      const r = await registrarPlantilla({ ok: false, mensaje: "" }, datos);
      if (!r.ok) throw new Error(r.mensaje);
      setTexto(null);
      router.refresh();
    } catch (e) {
      setError(true);
      setTexto(
        e instanceof Error ? e.message : "No se pudo subir la plantilla.",
      );
    } finally {
      if (input.current) input.current.value = "";
    }
  }

  return (
    <span className="flex flex-col items-end gap-0.5">
      <input
        ref={input}
        type="file"
        accept={ACCEPT}
        className="hidden"
        onChange={(e) => {
          const f = e.target.files?.[0];
          if (f) void cargar(f);
        }}
      />
      <Button
        type="button"
        size="sm"
        variant="outline"
        disabled={texto !== null && !error}
        onClick={() => input.current?.click()}
      >
        <FileUp className="size-4" />
        {tienePlantilla ? "Cambiar plantilla" : "Subir plantilla"}
      </Button>
      {texto && (
        <span
          className={`text-xs ${error ? "text-destructive" : "text-muted-foreground"}`}
        >
          {texto}
        </span>
      )}
    </span>
  );
}
