import "server-only";
import nodemailer from "nodemailer";

/**
 * Correo saliente por SMTP (spec 012). Sin CORREO_USUARIO y CORREO_CLAVE no se
 * envía nada y la aplicación sigue funcionando. Ver docs/VENTANILLA.md.
 */
export function correoConfigurado(): boolean {
  return Boolean(process.env.CORREO_USUARIO && process.env.CORREO_CLAVE);
}

/** Envía un correo; devuelve false si no está configurado o falló. */
export async function enviarCorreo(mensaje: {
  para: string;
  asunto: string;
  texto: string;
  html: string;
}): Promise<boolean> {
  if (!correoConfigurado()) return false;
  const usuario = process.env.CORREO_USUARIO!;
  const puerto = Number(process.env.CORREO_PUERTO ?? 465);
  try {
    await nodemailer
      .createTransport({
        host: process.env.CORREO_SERVIDOR ?? "smtp.gmail.com",
        port: puerto,
        secure: puerto === 465,
        requireTLS: puerto !== 465,
        auth: { user: usuario, pass: process.env.CORREO_CLAVE },
        connectionTimeout: 10_000,
        greetingTimeout: 10_000,
        socketTimeout: 15_000,
      })
      .sendMail({
        from: { name: "Ventanilla Cotecnova", address: usuario },
        // Como objeto: lo escrito no se interpreta como varios destinatarios.
        to: { name: "", address: mensaje.para },
        subject: mensaje.asunto,
        text: mensaje.texto,
        html: mensaje.html,
      });
    return true;
  } catch (e) {
    console.error("No se pudo enviar el correo", (e as Error).message);
    return false;
  }
}
