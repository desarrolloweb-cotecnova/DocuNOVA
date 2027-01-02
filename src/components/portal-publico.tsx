import { Poppins } from "next/font/google";
import Link from "next/link";
import { MapPin, MessageCircle, Phone } from "lucide-react";
import { LOGO_INSTITUCION, SITIO_WEB } from "@/lib/institucion";

const poppins = Poppins({
  subsets: ["latin"],
  weight: ["400", "500", "600", "700", "800"],
});

const ENLACES = [
  { href: "/ventanilla", texto: "Radicar" },
  { href: "/r", texto: "Consultar radicado" },
];

/**
 * Marco de las páginas sin sesión (ventanilla virtual y consulta), con la
 * apariencia del sitio web institucional desde el que se enlazan.
 */
export function PortalPublico({
  titulo,
  acento,
  descripcion,
  children,
}: {
  titulo: string;
  /** Final del título, en naranja. */
  acento: string;
  descripcion: string;
  children: React.ReactNode;
}) {
  return (
    <div
      className={`${poppins.className} flex min-h-screen flex-col bg-[#f2f2f2] print:bg-white`}
    >
      <header className="print:hidden">
        <div className="bg-primary text-primary-foreground">
          <div className="mx-auto flex max-w-6xl justify-end px-4 py-2 text-sm">
            <a href={SITIO_WEB} className="hover:underline">
              Ir a cotecnova.edu.co
            </a>
          </div>
        </div>
        <div className="bg-white shadow-sm">
          <div className="mx-auto flex max-w-6xl flex-wrap items-center justify-between gap-x-6 gap-y-3 px-4 py-4">
            <a href={SITIO_WEB} aria-label="Cotecnova, página principal">
              {LOGO_INSTITUCION ? (
                // eslint-disable-next-line @next/next/no-img-element
                <img src={LOGO_INSTITUCION} alt="Cotecnova" className="h-14" />
              ) : (
                <span className="block text-2xl leading-tight font-extrabold text-primary">
                  COTECNOVA
                  <span className="block text-xs font-medium text-[#525252]">
                    Corporación de Estudios Tecnológicos del Norte del Valle
                  </span>
                </span>
              )}
            </a>
            <nav className="flex flex-wrap gap-x-6 gap-y-2 text-[#525252]">
              {ENLACES.map((e) => (
                <Link key={e.href} href={e.href} className="hover:text-primary">
                  {e.texto}
                </Link>
              ))}
            </nav>
          </div>
        </div>
      </header>

      <div className="bg-linear-to-br from-[#00602f] to-[#3b8158] text-white print:hidden">
        <div className="mx-auto max-w-6xl px-4 pt-10 pb-24">
          <h1 className="text-3xl font-extrabold sm:text-5xl">
            {titulo} <span className="text-[#ff9a4d]">{acento}</span>
          </h1>
          <p className="mt-3 max-w-2xl text-lg">{descripcion}</p>
        </div>
      </div>

      <main className="mx-auto -mt-16 w-full max-w-6xl flex-1 px-4 pb-14 print:mt-0">
        {children}
      </main>

      <footer className="border-t bg-[#f2f2f2] text-sm text-[#525252] print:hidden">
        <div className="mx-auto flex max-w-6xl flex-wrap justify-between gap-x-10 gap-y-4 px-4 py-8">
          <p className="max-w-xs">
            Corporación de Estudios Tecnológicos del Norte del Valle
          </p>
          <ul className="flex flex-col gap-2">
            <li className="flex items-center gap-2">
              <Phone className="size-4" aria-hidden /> +57 316 246 28 52
            </li>
            <li className="flex items-center gap-2">
              <MessageCircle className="size-4" aria-hidden /> WhatsApp: +57 315
              433 86 04
            </li>
            <li className="flex items-center gap-2">
              <MapPin className="size-4" aria-hidden /> Calle 10 No. 3-95,
              Cartago, Valle del Cauca
            </li>
          </ul>
        </div>
        {/* Naranja oscurecido: el institucional no da contraste con texto blanco. */}
        <div className="bg-[#b84f06] text-white">
          <p className="mx-auto max-w-6xl px-4 py-3">
            Institución de Educación Superior vigilada por el Ministerio de
            Educación Nacional
          </p>
        </div>
      </footer>
    </div>
  );
}

/** Tarjeta blanca del portal. */
export function TarjetaPortal({
  titulo,
  children,
}: {
  titulo: string;
  children: React.ReactNode;
}) {
  return (
    <section className="rounded-2xl bg-white p-6 shadow-md sm:p-8 print:p-0 print:shadow-none">
      <h2 className="mb-5 text-xl font-bold text-primary print:hidden">
        {titulo}
      </h2>
      {children}
    </section>
  );
}
