"use client";

import { useRef, useState } from "react";
import { EditorContent, useEditor, useEditorState } from "@tiptap/react";
import type { Editor, JSONContent } from "@tiptap/react";
import StarterKit from "@tiptap/starter-kit";
import { TableKit } from "@tiptap/extension-table";
import Image from "@tiptap/extension-image";
import {
  Bold,
  ImagePlus,
  Italic,
  List,
  ListOrdered,
  Loader2,
  Redo2,
  Table,
  Underline,
  Undo2,
} from "lucide-react";
import { createClient } from "@/lib/supabase/client";
import { useToast } from "@/components/ui/toast";
import { cn } from "@/lib/utils";
import { urlImagen, type Anexo, type Nodo } from "@/lib/reuniones";

const EXTENSIONES: Record<string, string> = {
  "image/png": "png",
  "image/jpeg": "jpg",
  "image/webp": "webp",
};
const MAX_IMAGEN = 5 * 1024 * 1024;

/** Sube la imagen al bucket privado y devuelve su dirección dentro de la app. */
async function subirImagen(reunionId: string, archivo: File): Promise<string> {
  const ext = EXTENSIONES[archivo.type];
  if (!ext) throw new Error("Usa una imagen PNG, JPG o WebP.");
  if (archivo.size > MAX_IMAGEN) {
    throw new Error("La imagen supera los 5 MB.");
  }
  const ruta = `${reunionId}/${crypto.randomUUID()}.${ext}`;
  const { error } = await createClient()
    .storage.from("reuniones")
    .upload(ruta, archivo, { contentType: archivo.type });
  if (error) throw new Error(`No se pudo subir la imagen: ${error.message}`);
  return urlImagen(ruta);
}

function Boton({
  etiqueta,
  activo,
  onClick,
  children,
  disabled,
}: {
  etiqueta: string;
  activo?: boolean;
  onClick: () => void;
  children: React.ReactNode;
  disabled?: boolean;
}) {
  return (
    <button
      type="button"
      title={etiqueta}
      aria-label={etiqueta}
      aria-pressed={activo}
      disabled={disabled}
      onClick={onClick}
      className={cn(
        "flex h-8 min-w-8 items-center justify-center rounded px-1.5 text-xs hover:bg-accent disabled:opacity-40",
        activo && "bg-accent text-primary",
      )}
    >
      {children}
    </button>
  );
}

function Barra({
  editor,
  anexos,
  subiendo,
  onImagen,
}: {
  editor: Editor;
  anexos: Anexo[];
  subiendo: boolean;
  onImagen: (archivo: File) => void;
}) {
  const archivo = useRef<HTMLInputElement>(null);
  const e = useEditorState({
    editor,
    selector: ({ editor: x }) => ({
      negrita: x.isActive("bold"),
      cursiva: x.isActive("italic"),
      subrayado: x.isActive("underline"),
      vinetas: x.isActive("bulletList"),
      numeros: x.isActive("orderedList"),
      tabla: x.isActive("table"),
      deshacer: x.can().undo(),
      rehacer: x.can().redo(),
    }),
  });
  const c = () => editor.chain().focus();

  return (
    <div
      role="toolbar"
      aria-label="Formato del texto"
      className="flex flex-wrap items-center gap-0.5 border-b bg-muted/50 p-1"
    >
      <Boton
        etiqueta="Negrita"
        activo={e.negrita}
        onClick={() => c().toggleBold().run()}
      >
        <Bold className="size-4" />
      </Boton>
      <Boton
        etiqueta="Cursiva"
        activo={e.cursiva}
        onClick={() => c().toggleItalic().run()}
      >
        <Italic className="size-4" />
      </Boton>
      <Boton
        etiqueta="Subrayado"
        activo={e.subrayado}
        onClick={() => c().toggleUnderline().run()}
      >
        <Underline className="size-4" />
      </Boton>
      <Boton
        etiqueta="Viñetas"
        activo={e.vinetas}
        onClick={() => c().toggleBulletList().run()}
      >
        <List className="size-4" />
      </Boton>
      <Boton
        etiqueta="Numeración"
        activo={e.numeros}
        onClick={() => c().toggleOrderedList().run()}
      >
        <ListOrdered className="size-4" />
      </Boton>
      {e.tabla ? (
        <>
          <Boton
            etiqueta="Agregar fila"
            onClick={() => c().addRowAfter().run()}
          >
            + Fila
          </Boton>
          <Boton
            etiqueta="Agregar columna"
            onClick={() => c().addColumnAfter().run()}
          >
            + Columna
          </Boton>
          <Boton etiqueta="Quitar fila" onClick={() => c().deleteRow().run()}>
            − Fila
          </Boton>
          <Boton
            etiqueta="Quitar columna"
            onClick={() => c().deleteColumn().run()}
          >
            − Columna
          </Boton>
          <Boton
            etiqueta="Quitar tabla"
            onClick={() => c().deleteTable().run()}
          >
            Quitar tabla
          </Boton>
        </>
      ) : (
        <Boton
          etiqueta="Insertar tabla"
          onClick={() =>
            c().insertTable({ rows: 3, cols: 3, withHeaderRow: true }).run()
          }
        >
          <Table className="size-4" />
        </Boton>
      )}
      <Boton
        etiqueta="Insertar imagen"
        disabled={subiendo}
        onClick={() => archivo.current?.click()}
      >
        {subiendo ? (
          <Loader2 className="size-4 animate-spin" />
        ) : (
          <ImagePlus className="size-4" />
        )}
      </Boton>
      <input
        ref={archivo}
        type="file"
        accept={Object.keys(EXTENSIONES).join(",")}
        className="hidden"
        aria-hidden
        tabIndex={-1}
        onChange={(ev) => {
          const f = ev.target.files?.[0];
          ev.target.value = "";
          if (f) onImagen(f);
        }}
      />
      {anexos.length > 0 && (
        <select
          aria-label="Citar un anexo"
          value=""
          onChange={(ev) => {
            const a = anexos.find((x) => String(x.numero) === ev.target.value);
            if (!a) return;
            c()
              .insertContent([
                {
                  type: "text",
                  text: `(Anexo ${a.numero})`,
                  marks: [{ type: "link", attrs: { href: a.url } }],
                },
                { type: "text", text: " " },
              ])
              .run();
          }}
          className="h-8 rounded border border-input bg-background px-1 text-xs"
        >
          <option value="">Citar anexo…</option>
          {anexos.map((a) => (
            <option key={a.numero} value={a.numero}>
              Anexo {a.numero}. {a.titulo}
            </option>
          ))}
        </select>
      )}
      <span className="ml-auto flex">
        <Boton
          etiqueta="Deshacer"
          disabled={!e.deshacer}
          onClick={() => c().undo().run()}
        >
          <Undo2 className="size-4" />
        </Boton>
        <Boton
          etiqueta="Rehacer"
          disabled={!e.rehacer}
          onClick={() => c().redo().run()}
        >
          <Redo2 className="size-4" />
        </Boton>
      </span>
    </div>
  );
}

/** Editor de una sección del acta: formato, listas, tablas, imágenes y citas. */
export function EditorTexto({
  etiqueta,
  inicial,
  reunionId,
  anexos,
  onCambio,
}: {
  etiqueta: string;
  inicial: Nodo;
  reunionId: string;
  /** Anexos que ya se pueden citar. */
  anexos: Anexo[];
  onCambio: (doc: Nodo) => void;
}) {
  const { mostrar } = useToast();
  const [subiendo, setSubiendo] = useState(false);

  async function insertarImagen(destino: Editor, archivo: File) {
    setSubiendo(true);
    try {
      const src = await subirImagen(reunionId, archivo);
      destino.chain().focus().setImage({ src, alt: archivo.name }).run();
    } catch (e) {
      mostrar(e instanceof Error ? e.message : "Error al subir.", "error");
    } finally {
      setSubiendo(false);
    }
  }

  const editor = useEditor({
    immediatelyRender: false,
    extensions: [
      StarterKit.configure({
        heading: false,
        blockquote: false,
        code: false,
        codeBlock: false,
        horizontalRule: false,
        link: { openOnClick: false, protocols: ["http", "https"] },
      }),
      TableKit,
      Image,
    ],
    content: inicial as JSONContent,
    editorProps: {
      attributes: {
        "aria-label": etiqueta,
        role: "textbox",
        "aria-multiline": "true",
      },
      // Las imágenes ajenas no se archivarían con el acta: se suben aparte.
      transformPastedHTML: (html) => html.replace(/<img[^>]*>/gi, ""),
      handlePaste: (_vista, evento) => {
        const datos = evento.clipboardData;
        const f = datos?.files[0];
        // Word y Excel pegan también una foto del texto: se prefiere el texto.
        if (!f?.type.startsWith("image/") || datos?.getData("text/html")) {
          return false;
        }
        if (editor) void insertarImagen(editor, f);
        return true;
      },
      handleDrop: (_vista, evento) => {
        const f = evento.dataTransfer?.files[0];
        if (!f) return false;
        evento.preventDefault();
        if (editor) void insertarImagen(editor, f);
        return true;
      },
    },
    onUpdate: ({ editor: x }) => onCambio(x.getJSON() as Nodo),
  });

  return (
    <div className="texto-acta overflow-hidden rounded-md border border-input bg-background text-sm focus-within:ring-[3px] focus-within:ring-ring/50">
      {editor && (
        <Barra
          editor={editor}
          anexos={anexos}
          subiendo={subiendo}
          onImagen={(f) => void insertarImagen(editor, f)}
        />
      )}
      <EditorContent
        editor={editor}
        className="max-h-[32rem] overflow-y-auto"
      />
    </div>
  );
}
