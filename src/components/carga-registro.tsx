"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import { Upload, CheckCircle2, AlertCircle } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { EXTENSIONES_POR_TIPO } from "@/lib/formularios";
import type { TipoDocumento } from "@/lib/tipos";
import {
  prepararCargaRegistro,
  registrarCargaRegistro,
  type ResultadoRegistro,
} from "@/app/(app)/registros/actions";

const INICIAL: ResultadoRegistro = { ok: false, mensaje: "" };

/** Sube los bytes directo a la sesión reanudable de Drive y devuelve el ID. */
export function subirADrive(
  url: string,
  archivo: File,
  onProgreso: (pct: number) => void,
): Promise<string | null> {
  return new Promise((resolve, reject) => {
    const xhr = new XMLHttpRequest();
    xhr.open("PUT", url, true);
    xhr.setRequestHeader(
      "content-type",
      archivo.type || "application/octet-stream",
    );
    xhr.upload.onprogress = (e) => {
      if (e.lengthComputable)
        onProgreso(Math.round((e.loaded / e.total) * 100));
    };
    xhr.onload = () => {
      if (xhr.status < 200 || xhr.status >= 300) {
        reject(new Error(`El archivo no se pudo subir (HTTP ${xhr.status}).`));
        return;
      }
      try {
        resolve((JSON.parse(xhr.responseText) as { id?: string }).id ?? null);
      } catch {
        resolve(null);
      }
    };
    xhr.onerror = () =>
      reject(new Error("Se perdió la conexión mientras se subía el archivo."));
    xhr.send(archivo);
  });
}

/** Adjunta el archivo de un documento de tipo consulta o formato a Drive. */
export function CargaRegistro({
  documentoId,
  tipo,
}: {
  documentoId: string;
  tipo: TipoDocumento;
}) {
  const router = useRouter();
  const [estado, setEstado] = useState<ResultadoRegistro>(INICIAL);
  const [pending, setPending] = useState(false);
  const [progreso, setProgreso] = useState<number | null>(null);
  const accept = EXTENSIONES_POR_TIPO[tipo].map((e) => `.${e}`).join(",");

  async function enviar(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const form = e.currentTarget;
    const archivo = new FormData(form).get("archivo");
    if (!(archivo instanceof File) || archivo.size === 0) {
      setEstado({ ok: false, mensaje: "Selecciona un archivo." });
      return;
    }
    setPending(true);
    setEstado(INICIAL);
    setProgreso(0);
    try {
      const destino = await prepararCargaRegistro({
        documentoId,
        nombre: archivo.name,
        tipo: archivo.type,
        tamano: archivo.size,
      });
      if (!destino.ok) {
        setEstado(destino);
        return;
      }
      const driveFileId = await subirADrive(
        destino.uploadUrl,
        archivo,
        setProgreso,
      );
      if (!driveFileId) {
        setEstado({
          ok: false,
          mensaje: "Drive no devolvió el identificador del archivo.",
        });
        return;
      }
      const datos = new FormData();
      datos.set("documento_id", documentoId);
      datos.set("drive_file_id", driveFileId);
      const resultado = await registrarCargaRegistro(INICIAL, datos);
      setEstado(resultado);
      if (resultado.ok) {
        form.reset();
        router.refresh();
      }
    } catch (error) {
      setEstado({
        ok: false,
        mensaje:
          error instanceof Error ? error.message : "Error al subir el archivo.",
      });
    } finally {
      setPending(false);
      setProgreso(null);
    }
  }

  return (
    <form onSubmit={enviar} className="flex flex-col gap-3">
      <div className="flex flex-col gap-1">
        <Label htmlFor="archivo">
          {tipo === "consulta" ? "Archivo PDF" : "Formato diligenciado"}
        </Label>
        <Input
          id="archivo"
          name="archivo"
          type="file"
          accept={accept}
          required
        />
        <p className="text-xs text-muted-foreground">
          Formatos permitidos: {accept.replaceAll(",", ", ")} · máximo 25 MB. Se
          guardará en Drive con tu nombre y la fecha.
        </p>
      </div>
      {progreso !== null && (
        <p className="text-xs text-muted-foreground">Subiendo… {progreso}%</p>
      )}
      {estado.mensaje && (
        <p
          className={`flex items-center gap-1.5 text-sm ${
            estado.ok ? "text-primary" : "text-destructive"
          }`}
        >
          {estado.ok ? (
            <CheckCircle2 className="size-4" />
          ) : (
            <AlertCircle className="size-4" />
          )}
          {estado.mensaje}
        </p>
      )}
      <div>
        <Button type="submit" size="sm" disabled={pending}>
          <Upload className="size-4" />
          {pending ? "Cargando…" : "Adjuntar"}
        </Button>
      </div>
    </form>
  );
}
