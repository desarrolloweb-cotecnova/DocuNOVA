import { test, expect } from "@playwright/test";

test.describe("Páginas públicas", () => {
  test("la ventanilla virtual y la consulta abren sin sesión", async ({
    page,
  }) => {
    await page.goto("/ventanilla");
    await expect(
      page.getByRole("heading", { name: "Ventanilla virtual" }),
    ).toBeVisible();
    await page.getByLabel("Número de radicado").fill("no-existe");
    await page.getByRole("button", { name: "Consultar" }).click();
    await expect(page).toHaveURL(/\/r\?n=no-existe$/);
    await expect(page.getByText(/no encontramos ese radicado/i)).toBeVisible();
  });
});

test.describe("Autenticación", () => {
  test("la página de login muestra el botón de Google", async ({ page }) => {
    await page.goto("/login");

    await expect(
      page.getByText(/sistema de gestión de documentos/i),
    ).toBeVisible();

    await expect(
      page.getByRole("button", { name: /iniciar sesión con google/i }),
    ).toBeVisible();
  });

  test("una ruta privada redirige a /login sin sesión", async ({ page }) => {
    await page.goto("/dashboard");
    await expect(page).toHaveURL(/\/login$/);
  });
});
