import { Fragment } from "react";
import type { Nodo } from "@/lib/reuniones";

const ETIQUETAS: Record<string, React.ElementType> = {
  paragraph: "p",
  bulletList: "ul",
  orderedList: "ol",
  listItem: "li",
  tableRow: "tr",
};

function Texto({ nodo }: { nodo: Nodo }) {
  return (nodo.marks ?? []).reduce<React.ReactNode>((hijo, m) => {
    switch (m.type) {
      case "bold":
        return <strong>{hijo}</strong>;
      case "italic":
        return <em>{hijo}</em>;
      case "underline":
        return <u>{hijo}</u>;
      case "strike":
        return <s>{hijo}</s>;
      case "link":
        return (
          <a href={m.attrs?.href} target="_blank" rel="noopener noreferrer">
            {hijo}
          </a>
        );
      default:
        return hijo;
    }
  }, nodo.text);
}

function Elemento({ nodo }: { nodo: Nodo }) {
  const hijos = nodo.content?.map((h, i) => <Elemento key={i} nodo={h} />);
  switch (nodo.type) {
    case "text":
      return <Texto nodo={nodo} />;
    case "hardBreak":
      return <br />;
    case "image":
      return (
        // eslint-disable-next-line @next/next/no-img-element -- imagen privada
        <img src={String(nodo.attrs?.src)} alt={String(nodo.attrs?.alt)} />
      );
    case "table":
      return (
        <div className="tableWrapper">
          <table>
            <tbody>{hijos}</tbody>
          </table>
        </div>
      );
    case "tableCell":
    case "tableHeader": {
      const Celda = nodo.type === "tableCell" ? "td" : "th";
      return (
        <Celda
          colSpan={Number(nodo.attrs?.colspan)}
          rowSpan={Number(nodo.attrs?.rowspan)}
        >
          {hijos}
        </Celda>
      );
    }
    default: {
      const Etiqueta = ETIQUETAS[nodo.type];
      if (!Etiqueta) return <Fragment>{hijos}</Fragment>;
      // Un párrafo vacío conserva su alto, como en el editor.
      return <Etiqueta>{hijos ?? <br />}</Etiqueta>;
    }
  }
}

/**
 * Muestra el texto del acta. Construye elementos de React a partir de nodos ya
 * depurados por `normalizarActa`: nunca inserta HTML.
 */
export function TextoEnriquecido({ doc }: { doc: Nodo }) {
  return (
    <div className="texto-acta">
      <Elemento nodo={doc} />
    </div>
  );
}
