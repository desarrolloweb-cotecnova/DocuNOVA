/**
 * Ayuda contextual: texto de orientación según la página que el usuario está
 * viendo. Se muestra desde el botón de ayuda (?) del encabezado.
 */
export type AyudaContenido = { titulo: string; texto: string };

const AYUDA: { prefijo: string; contenido: AyudaContenido }[] = [
  {
    prefijo: "/dashboard",
    contenido: {
      titulo: "Panel",
      texto:
        "Resumen de tu actividad: registros recientes, documentos disponibles y accesos rápidos a los módulos. Haz clic en cada tarjeta para ver el detalle.",
    },
  },
  {
    prefijo: "/dependencias",
    contenido: {
      titulo: "Dependencias",
      texto:
        "Oficinas productoras agrupadas por proceso. Crea, edita o elimina oficinas y asigna sus responsables.",
    },
  },
  {
    prefijo: "/trd",
    contenido: {
      titulo: "Tablas de Retención Documental (TRD)",
      texto:
        "Filtra por Eje → Macroproceso → Proceso → Dependencia para ver su TRD. Consulta y elabora las series, subseries y tipos documentales con su soporte, tiempos de retención y disposición final. Envía la TRD a revisión, apruébala o recházala según tu rol, y exporta a PDF para imprimir.",
    },
  },
  {
    prefijo: "/documentos",
    contenido: {
      titulo: "Documentos",
      texto:
        "Definición de documentos por dependencia: consulta (adjuntar PDF), formato (descargar, diligenciar y adjuntar) o formulario electrónico (campos personalizados). Créalos, márcalos como públicos y actívalos para que puedan usarse en registros.",
    },
  },
  {
    prefijo: "/registros",
    contenido: {
      titulo: "Registros",
      texto:
        "A partir de un documento activo, crea un registro documental. Aquí ves los documentos disponibles y los registros que has creado.",
    },
  },
  {
    prefijo: "/consulta",
    contenido: {
      titulo: "Consulta",
      texto:
        "Busca registros por proceso, dependencia o documento. La tabla muestra el proceso, la dependencia, el documento, la fecha y el estado.",
    },
  },
  {
    prefijo: "/correspondencia",
    contenido: {
      titulo: "Correspondencia",
      texto:
        "Ventanilla única de comunicaciones oficiales. La ventanilla radica lo que llega (y corrige lo mal digitado, con traza), adjunta el PDF y lo reparte a una oficina con un responsable. El responsable de una oficina también radica las internas que ella envía y consulta su entrega. Para una salida o una respuesta, la oficina la radica y obtiene el número de inmediato, lo escribe en su documento y adjunta el PDF final; puede pedir aprobación y firma, que es opcional. Cuando el documento sale, la oficina lo marca como enviado y, si era una respuesta, se cierra la entrada. Lo que elabora la institución no lleva etiqueta. Los plazos se cuentan en días hábiles. En cada entrada puedes imprimir la etiqueta con el radicado y su código QR; al leerlo en el buscador se abre la comunicación. Si ya adjuntaste el PDF, «PDF con sticker» entrega el documento con la etiqueta en la primera página. En «Entregas» la ventanilla genera la planilla de lo que requiere firma de recibido, registra quién recibió y adjunta la planilla firmada. La bandeja se filtra por fecha y oficina y se exporta a Excel.",
    },
  },
  {
    prefijo: "/notificaciones",
    contenido: {
      titulo: "Notificaciones",
      texto:
        "Avisos del sistema sobre tus dependencias: TRD enviada a revisión, aprobada o rechazada; documentos activados o archivados; registros completados o anulados. Haz clic en una notificación para abrir el módulo relacionado o márcalas como leídas.",
    },
  },
  {
    prefijo: "/configuracion",
    contenido: {
      titulo: "Configuración",
      texto:
        "Administración del sistema en pestañas: Usuarios (activa cuentas y asigna roles), Estructura organizacional, Componentes de Memoria Corporativa y Monitoreo Supabase (uso del plan y estado de la base de datos). Solo disponible para superadmin y rector; el administrador ve únicamente los componentes de Memoria Corporativa.",
    },
  },
  {
    prefijo: "/memoria",
    contenido: {
      titulo: "Memoria Corporativa",
      texto:
        "Repositorio institucional en cuatro categorías: Memoria Histórica, Memoria de Gobierno, Memoria Activa y Banco de Proyectos. Los gestores cargan documentos (quedan pendientes) y los administradores los publican. Los documentos públicos los consulta cualquier usuario; los privados, solo los gestores.",
    },
  },
  {
    prefijo: "/perfil",
    contenido: {
      titulo: "Mi perfil",
      texto:
        "Tus datos en DocuNOVA. El rol lo asigna un administrador. Tu documento de identidad es un dato reservado, visible solo para ti y el administrador de usuarios.",
    },
  },
];

const POR_DEFECTO: AyudaContenido = {
  titulo: "Ayuda",
  texto:
    "DocuNOVA es el sistema de gestión de documentos electrónicos de archivo de Cotecnova. Usa el menú de la izquierda para navegar entre los módulos.",
};

/** Devuelve la ayuda correspondiente a la ruta actual. */
export function ayudaParaRuta(pathname: string): AyudaContenido {
  const encontrado = AYUDA.find(
    (a) => pathname === a.prefijo || pathname.startsWith(`${a.prefijo}/`),
  );
  return encontrado?.contenido ?? POR_DEFECTO;
}
