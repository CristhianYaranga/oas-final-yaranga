"""Recorre los casos de uso en el frontend y guarda capturas PNG para el informe.

Uso:  uv run --with playwright python scripts/capturas_frontend.py <BASE_URL> <carpeta_salida>
Usa el Google Chrome instalado (channel="chrome"); no descarga navegadores.
"""
import random
import sys
from pathlib import Path

from playwright.sync_api import sync_playwright

BASE = sys.argv[1].rstrip("/")
OUT = Path(sys.argv[2])
OUT.mkdir(parents=True, exist_ok=True)
CURSO_LLENO = "Repaso Villarreal"  # curso semilla con 1 cupo


def dni():
    return str(random.randint(40000000, 79999999))


def captura(page, nombre):
    page.wait_for_timeout(700)
    page.screenshot(path=str(OUT / nombre), full_page=True)
    print("captura:", nombre)


def limpiar_aviso(page):
    page.eval_on_selector("#aviso", "e => { e.classList.add('oculto'); e.textContent = ''; }")


def aviso(page):
    el = page.locator("#aviso")
    el.wait_for(state="visible", timeout=10000)
    return el.inner_text()


def pestana(page, nombre):
    page.click(f'.pestana[data-tab="{nombre}"]')
    page.wait_for_timeout(800)


def registrar_alumno(page, nombres, carrera):
    pestana(page, "alumnos")
    f = page.locator("#form-alumno")
    f.locator('[name="nombres"]').fill(nombres)
    f.locator('[name="dni"]').fill(dni())
    f.locator('[name="telefono"]').fill("9" + str(random.randint(10000000, 99999999)))
    usuario = nombres.split()[0].lower().translate(str.maketrans("áéíóúñ", "aeioun"))
    f.locator('[name="email"]').fill(usuario + "@correo.pe")
    limpiar_aviso(page)
    f.locator('[name="carrera_objetivo"]').fill(carrera)
    f.locator('button[type="submit"]').click()
    return aviso(page)


def matricular(page, alumno_txt, curso_txt):
    pestana(page, "matriculas")
    for sel, txt in (("#sel-alumno", alumno_txt), ("#sel-curso", curso_txt)):
        valor = page.eval_on_selector(
            sel, "(s, t) => [...s.options].find(o => o.text.includes(t))?.value", txt)
        page.select_option(sel, valor)
    limpiar_aviso(page)
    page.click('#form-matricula button[type="submit"]')
    return aviso(page)


with sync_playwright() as p:
    nav = p.chromium.launch(channel="chrome", headless=True)
    page = nav.new_page(viewport={"width": 1366, "height": 860}, device_scale_factor=1)
    page.on("dialog", lambda d: d.accept())  # confirmación de "Anular"
    page.goto(BASE, wait_until="networkidle")
    page.wait_for_selector(".tarjeta")
    page.wait_for_function("!document.querySelector('#versiones').textContent.includes('cargando')")
    captura(page, "fe-01-cursos-vacantes.png")

    # CU1: registrar alumnos
    print(registrar_alumno(page, "Lucía Ramos Ccahuana", "Ing. de Sistemas – UNI"))
    captura(page, "fe-02-alumno-registrado.png")
    print(registrar_alumno(page, "Diego Flores Quispe", "Medicina – San Marcos"))

    # CU2: registrar curso
    pestana(page, "cursos")
    page.click("details.formulario summary")
    f = page.locator("#form-curso")
    f.locator('[name="nombre"]').fill("Ciclo Pre-Católica – Tarde")
    f.locator('[name="area"]').select_option("Letras")
    f.locator('[name="turno"]').select_option("Tarde")
    f.locator('[name="docente"]').fill("Lic. Ana Salas")
    f.locator('[name="precio"]').fill("690")
    f.locator('[name="cupos_totales"]').fill("20")
    limpiar_aviso(page)
    f.locator('button[type="submit"]').click()
    print(aviso(page))
    captura(page, "fe-03-curso-registrado.png")

    # CU3: matrícula que pasa por los 3 servicios
    print(matricular(page, "Lucía Ramos", CURSO_LLENO))
    captura(page, "fe-04-matricula-creada.png")

    # CU5: curso lleno -> "Sin vacantes"
    print(matricular(page, "Diego Flores", CURSO_LLENO))
    captura(page, "fe-05-sin-vacantes.png")

    # CU4: anular y ver historial del alumno
    pestana(page, "matriculas")
    limpiar_aviso(page)
    page.locator("[data-anular]").first.click()
    print(aviso(page))
    valor = page.eval_on_selector(
        "#filtro-alumno", "s => [...s.options].find(o => o.text.includes('Lucía Ramos'))?.value")
    page.select_option("#filtro-alumno", valor)
    page.wait_for_timeout(800)
    captura(page, "fe-06-anulada-historial.png")

    pestana(page, "cursos")
    captura(page, "fe-07-cursos-final.png")
    nav.close()
