"""Genera el informe PDF de la AP10 con la documentación del repo y las evidencias de docs/evidencias/.

Uso:  uv run --with markdown --with pillow python scripts/informe.py
Salida: docs/informe-AP10-yaranga.pdf (usa el Google Chrome instalado para imprimir el HTML a PDF).
Las capturas de la consola se recortan para quitar las pestañas y la barra de favoritos del navegador.
"""
import html
import re
import shutil
import subprocess
import tempfile
from pathlib import Path

import markdown
from PIL import Image

RAIZ = Path(__file__).resolve().parent.parent
EV = RAIZ / "docs" / "evidencias"
SALIDA = RAIZ / "docs" / "informe-AP10-yaranga.pdf"
TMP = Path(tempfile.mkdtemp(prefix="informe-"))


def md(ruta):
    texto = (RAIZ / ruta).read_text(encoding="utf-8")
    texto = re.sub(r"^# .*\n", "", texto, count=1)  # el título lo pone el informe
    return markdown.markdown(texto, extensions=["tables", "fenced_code"])


def img(nombre, pie, recortar=False):
    origen = EV / nombre if (EV / nombre).exists() else RAIZ / "docs" / nombre
    if not origen.exists():
        return f'<p class="falta">Falta la evidencia <code>{nombre}</code></p>'
    destino = TMP / nombre
    if recortar:  # capturas de pantalla completa del navegador: solo la consola de AWS
        im = Image.open(origen)
        w, h = im.size
        sx, sy = w / 1920, h / 1080
        im.crop((int(82 * sx), int(152 * sy), int(1888 * sx), int(1050 * sy))).save(destino)
    else:
        shutil.copy(origen, destino)
    return f'<figure><img src="{destino.as_uri()}"><figcaption>{html.escape(pie)}</figcaption></figure>'


def txt(nombre, desde=None, hasta=None, ultimas=None):
    ruta = EV / nombre
    if not ruta.exists():
        return f'<p class="falta">Falta la evidencia <code>{nombre}</code></p>'
    lineas = ruta.read_text(encoding="utf-8", errors="replace").splitlines()
    if desde:
        lineas = lineas[next(i for i, l in enumerate(lineas) if desde in l):]
    if hasta:
        lineas = lineas[:next((i for i, l in enumerate(lineas) if hasta in l), len(lineas))]
    if ultimas:
        lineas = lineas[-ultimas:]
    return f"<pre>{html.escape(chr(10).join(lineas))}</pre>"


def tabla_hpa():
    ruta = EV / "cli-03-hpa.txt"
    if not ruta.exists():
        return ""
    filas, hora = [], None
    for l in ruta.read_text().splitlines():
        if l.startswith("--- "):
            hora = l[4:]
        elif l.startswith("matriculas-svc ") and hora:
            m = re.search(r"cpu: (\S+)\s+(\d+)\s+(\d+)\s+(\d+)", l)
            if m:
                filas.append(f"<tr><td>{hora}</td><td>{m[1]}</td><td>{m[4]}</td></tr>")
    return ("<table><tr><th>Hora</th><th>CPU actual / objetivo</th><th>Réplicas</th></tr>"
            + "".join(filas) + "</table>")


secciones = []
S = secciones.append

S(f"""<section class="portada">
<h1>PreU Cumbre</h1><h2>Sistema de matrículas con microservicios en AWS</h2>
<p class="sub">Proyecto final · OAS (Orquestadores y Automatización de Software) · S13 · AP10</p>
<p><b>Alumno:</b> Cristhian Yaranga Julian</p>
<p><b>Repositorio:</b> https://github.com/CristhianYaranga/oas-final-yaranga</p>
<p><b>Entorno:</b> AWS Academy Learner Lab · us-east-1</p>
<p><b>Fecha:</b> 4 de diciembre de 2026</p>
<div class="resumen"><b>Resumen.</b> Tres microservicios FastAPI (alumnos, cursos y matrículas) y un frontend web, desplegados
en Amazon EKS detrás de un Application Load Balancer, con RDS PostgreSQL privado (un esquema por servicio), imágenes en ECR,
credenciales de base de datos en Secrets Manager sincronizadas con External Secrets, autoescalado HPA, alarmas de CloudWatch,
infraestructura con Terraform y CI/CD con GitHub Actions. Todo se levanta con <code>scripts/up.sh</code> (18 min 29 s)
y se destruye con <code>scripts/down.sh</code>.</div>
</section>""")

S(f"<section><h1>1. Caso de negocio</h1>{md('docs/caso.md')}</section>")

S(f"""<section><h1>2. Arquitectura</h1>
{img('arquitectura.png', 'Diagrama de arquitectura (docs/arquitectura.drawio)')}
<h2>Componentes y justificación</h2>{md('docs/componentes.md')}</section>""")

S("<section><h1>3. Decisiones de arquitectura (ADR)</h1>"
  + "".join(f"<div class='adr'><h2>{(RAIZ / p).read_text().splitlines()[0].lstrip('# ')}</h2>{md(p)}</div>"
            for p in sorted(str(x.relative_to(RAIZ)) for x in (RAIZ / "docs/adr").glob("*.md")))
  + "</section>")

S(f"""<section><h1>4. Infraestructura en AWS (Terraform)</h1>
<p><code>scripts/up.sh</code> crea el bucket del estado remoto, aplica <code>infra/main</code> (VPC, EKS, RDS, ECR, add-ons,
SNS y alarmas), construye y sube las 4 imágenes <code>v1.0.0</code>, despliega <code>k8s/overlays/eks</code> y espera el ALB.
Tiempo total: <b>18 min 29 s</b>. Por las restricciones del Learner Lab no se crean recursos IAM (se usa <code>LabRole</code>)
y no se usa CloudFront (ver ADR 0003).</p>
<h2>Salidas de Terraform y estado de los recursos (AWS CLI)</h2>
{txt('cli-01-infra.txt', hasta='$ kubectl get nodes')}
{img('aws-02-vpc.png', 'VPC precumbre-vpc (10.0.0.0/16) disponible', True)}
{img('aws-03-eks-cluster.png', 'Clúster precumbre-eks en estado Active (Kubernetes 1.37)', True)}
{img('aws-04a-eks-detalle.png', 'Detalle del clúster: 2 nodos, 17 pods, rol del clúster = LabRole', True)}
{img('aws-04b-ec2-nodos.png', 'Nodos del node group: 2 × t3.small, uno por zona de disponibilidad', True)}
{img('aws-05-rds.png', 'RDS precumbre-db (PostgreSQL, db.t4g.micro): Publicly accessible = No, SG solo desde EKS', True)}
{img('aws-07-secrets.png', 'Secreto de RDS gestionado por AWS en Secrets Manager (el valor no se muestra)', True)}
{img('aws-06-ecr.png', 'Los 4 repositorios de ECR con etiquetas inmutables', True)}
{img('aws-08-alb.png', 'ALB precumbre-alb: Active, internet-facing, 2 AZ, listener HTTP:80 con 5 reglas', True)}
{img('aws-09-target-groups.png', 'Target group de matrículas: 2 targets Healthy (pods por IP, puerto 8000)', True)}
</section>""")

S(f"""<section><h1>5. Despliegue en Kubernetes (EKS)</h1>
{txt('cli-01-infra.txt', desde='$ kubectl get nodes')}</section>""")

S(f"""<section><h1>6. Casos de uso en la aplicación desplegada</h1>
<p>URL: <code>http://precumbre-alb-1390750946.us-east-1.elb.amazonaws.com</code>. Capturas tomadas con Chrome
headless (<code>scripts/capturas_frontend.py</code>) sobre la aplicación en AWS.</p>
{img('fe-01-cursos-vacantes.png', 'Cursos con barra de vacantes; en el pie, las versiones de los 3 servicios')}
{img('fe-02-alumno-registrado.png', 'CU1: registro de alumno')}
{img('fe-03-curso-registrado.png', 'CU2: registro de curso')}
{img('fe-04-matricula-creada.png', 'CU3: matrícula (matriculas-svc valida el alumno y reserva el cupo en cursos-svc)')}
{img('fe-05-sin-vacantes.png', 'CU5: curso lleno → «Sin vacantes» (409), no se crea la matrícula')}
{img('fe-06-anulada-historial.png', 'CU4: matrícula anulada (cupo liberado) e historial del alumno')}
{img('fe-07-cursos-final.png', 'Estado final de los cursos')}
</section>""")

S(f"""<section><h1>7. CI/CD con GitHub Actions</h1>
<p>Al hacer push sobre <code>services/matriculas-svc/**</code>, el workflow <code>deploy-matriculas.yml</code> corre los
tests, construye la imagen con la etiqueta <code>v1.0.&lt;run&gt;</code>, la sube a ECR y hace <code>kubectl set image</code> +
<code>rollout status</code>. En el Learner Lab no hay OIDC: el pipeline usa las credenciales temporales del lab guardadas
como secrets del repositorio. Cambio visible: nuevo mensaje de confirmación de matrícula.</p>
{img('gh-01-pipeline-verde.png', 'Ejecución #1 del pipeline: tests y despliegue en verde (1 min 20 s)')}
{img('gh-02-job-deploy.png', 'Pasos del job de despliegue')}
{txt('cli-05-cicd.txt', hasta='$ gh run view')}
{img('aws-13-ecr-nueva-tag.png', 'ECR: etiquetas v1.0.0 y v1.0.1 de matriculas-svc', True)}
{img('fe-08-cicd-nueva-version.png', 'Frontend tras el despliegue: mensaje nuevo y «matriculas v1.0.1» en el pie')}
</section>""")

S(f"""<section><h1>8. Prueba de carga y autoescalado (HPA)</h1>
<p>k6 (<code>loadtest/k6.js</code>) con rampa hasta 60 usuarios virtuales durante 3 min 30 s contra el ALB.
El HPA de <code>matriculas-svc</code> (objetivo 50 % de CPU, 2–6 réplicas) escaló de 2 a 6 réplicas.</p>
<h2>Evolución del HPA</h2>{tabla_hpa()}
<h2>Resumen de k6</h2>{txt('cli-02-k6.txt', desde='checks_total', hasta='running (')}
</section>""")

S(f"""<section><h1>9. Monitoreo: alarma de errores 5XX</h1>
<p>Se generaron 30 respuestas HTTP 500 con <code>/api/cursos/test/error</code>. La alarma
<code>precumbre-alb-5xx</code> (5XX del ALB + 5XX de los targets ≥ 1 en 60 s) pasó a ALARM y publica en el tema SNS
<code>precumbre-alertas</code>. La alarma de CPU de RDS (&gt; 70 %) usa el mismo tema.</p>
{txt('cli-04-alarma-5xx.txt')}
{img('aws-11-alarma-5xx.png', 'CloudWatch: alarma precumbre-alb-5xx en estado In alarm', True)}
</section>""")

S(f"""<section><h1>10. Cierre y costos</h1>
<p><code>scripts/down.sh</code> borra los recursos de Kubernetes, espera a que el controlador elimine el ALB y los target
groups, ejecuta <code>terraform destroy</code> y verifica que no queden recursos con costo.</p>
{txt('cli-06-down.txt', ultimas=40)}
{img('aws-14a-destroy-en-curso.png', 'EC2 durante down.sh: los nodos precumbre-eks-nodo pasan a Terminated', True)}
{md('docs/costos.md')}</section>""")

CSS = """
@page { size: A4; margin: 16mm 14mm; }
body { font-family: 'Noto Sans', 'DejaVu Sans', sans-serif; font-size: 10pt; color: #1b2733; line-height: 1.45; }
section { page-break-before: always; } section.portada { page-break-before: avoid; }
.portada { padding-top: 60mm; } .portada h1 { font-size: 34pt; color: #1e3557; margin: 0; }
.portada h2 { font-size: 16pt; color: #e07b00; border: 0; margin-top: 4px; } .sub { color: #555; }
.resumen { margin-top: 18mm; padding: 10px 14px; background: #f3f6fa; border-left: 4px solid #1e3557; }
h1 { font-size: 18pt; color: #1e3557; border-bottom: 2px solid #e07b00; padding-bottom: 4px; }
h2 { font-size: 13pt; color: #1e3557; margin-top: 16px; } h3 { font-size: 11pt; }
table { border-collapse: collapse; width: 100%; margin: 8px 0; font-size: 8.5pt; page-break-inside: auto; }
th, td { border: 1px solid #ccd5df; padding: 3px 6px; text-align: left; vertical-align: top; } th { background: #eef2f7; }
pre { background: #0f1720; color: #d7e3ee; padding: 8px 10px; font-size: 7pt; line-height: 1.3; white-space: pre-wrap;
      word-break: break-all; border-radius: 4px; }
code { font-size: 8.5pt; background: #eef2f7; padding: 0 3px; } pre code { background: none; padding: 0; }
figure { margin: 10px 0; page-break-inside: avoid; text-align: center; }
figure img { max-width: 100%; max-height: 225mm; border: 1px solid #ccd5df; }
figcaption { font-size: 8.5pt; color: #555; margin-top: 3px; font-style: italic; }
.adr { page-break-inside: auto; margin-bottom: 14px; } .falta { color: #b00; font-style: italic; }
"""

doc = f"<!DOCTYPE html><html lang='es'><head><meta charset='utf-8'><style>{CSS}</style></head><body>{''.join(secciones)}</body></html>"
html_tmp = TMP / "informe.html"
html_tmp.write_text(doc, encoding="utf-8")
subprocess.run(["google-chrome-stable", "--headless=new", "--disable-gpu", "--no-pdf-header-footer",
                f"--print-to-pdf={SALIDA}", html_tmp.as_uri()], check=True, capture_output=True)
print("PDF:", SALIDA, f"({SALIDA.stat().st_size // 1024} KB)")
print("Faltan:", re.findall(r"Falta la evidencia <code>([^<]+)", doc) or "nada")
