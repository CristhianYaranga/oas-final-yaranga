// PreU Cumbre: frontend vanilla. Solo usa rutas relativas /api/... (mismo dominio: nginx o CloudFront).
"use strict";

const $ = (sel) => document.querySelector(sel);
const estado = { alumnos: [], cursos: [] };
const soles = (n) => "S/ " + Number(n).toFixed(2);
const esc = (s) => String(s ?? "").replace(/[&<>"']/g, (c) =>
  ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" }[c]));

// ---------- Llamadas a la API ----------
async function api(ruta, opciones = {}) {
  const resp = await fetch(ruta, {
    headers: { "Content-Type": "application/json" },
    ...opciones,
  });
  let cuerpo = null;
  try { cuerpo = await resp.json(); } catch { /* respuesta sin JSON */ }
  if (!resp.ok) {
    let msg = `Error ${resp.status}`;
    if (cuerpo && typeof cuerpo.detail === "string") msg = cuerpo.detail;
    else if (cuerpo && Array.isArray(cuerpo.detail)) {
      msg = "Datos inválidos: " + cuerpo.detail.map((d) => `${d.loc.at(-1)} (${d.msg})`).join(", ");
    }
    throw new Error(msg);
  }
  return cuerpo;
}

function aviso(texto, tipo = "ok") {
  const el = $("#aviso");
  el.textContent = texto;
  el.className = `aviso ${tipo}`;
  clearTimeout(aviso.t);
  aviso.t = setTimeout(() => el.classList.add("oculto"), 5000);
}

function datosDe(form) {
  return Object.fromEntries(new FormData(form).entries());
}

// ---------- Pestañas ----------
document.querySelectorAll(".pestana").forEach((btn) =>
  btn.addEventListener("click", () => {
    document.querySelectorAll(".pestana").forEach((b) => b.classList.toggle("activa", b === btn));
    document.querySelectorAll(".panel").forEach((p) =>
      p.classList.toggle("oculto", p.id !== `tab-${btn.dataset.tab}`));
    cargarTodo();
  }));

// ---------- Cursos ----------
async function cargarCursos() {
  estado.cursos = await api("/api/cursos");
  const cont = $("#lista-cursos");
  if (!estado.cursos.length) {
    cont.innerHTML = `<p class="vacio">Aún no hay cursos registrados.</p>`;
    return;
  }
  cont.innerHTML = estado.cursos.map((c) => {
    const pct = Math.round((c.cupos_ocupados / c.cupos_totales) * 100);
    const nivel = c.vacantes === 0 ? "lleno" : pct >= 75 ? "casi" : "libre";
    return `
      <article class="tarjeta">
        <div class="etiquetas">
          <span class="chip area-${esc(c.area).normalize("NFD").replace(/[^a-zA-Z]/g, "")}">${esc(c.area)}</span>
          <span class="chip">${esc(c.turno)}</span>
        </div>
        <h3>${esc(c.nombre)}</h3>
        <p class="docente">${esc(c.docente)}</p>
        <p class="precio">${soles(c.precio)}</p>
        <div class="barra" title="${c.cupos_ocupados} de ${c.cupos_totales} cupos ocupados">
          <div class="relleno ${nivel}" style="width:${pct}%"></div>
        </div>
        <p class="cupos">${c.cupos_ocupados}/${c.cupos_totales} ocupados ·
          <strong class="${nivel}">${c.vacantes === 0 ? "Sin vacantes" : c.vacantes + " vacante(s)"}</strong></p>
      </article>`;
  }).join("");
}

$("#form-curso").addEventListener("submit", async (e) => {
  e.preventDefault();
  const d = datosDe(e.target);
  d.precio = Number(d.precio);
  d.cupos_totales = Number(d.cupos_totales);
  try {
    const c = await api("/api/cursos", { method: "POST", body: JSON.stringify(d) });
    aviso(`Curso "${c.nombre}" registrado`);
    e.target.reset();
    await cargarCursos();
  } catch (err) { aviso(err.message, "error"); }
});
$("#recargar-cursos").addEventListener("click", () => cargarCursos().catch((e) => aviso(e.message, "error")));

// ---------- Alumnos ----------
async function cargarAlumnos() {
  estado.alumnos = await api("/api/alumnos");
  $("#tabla-alumnos").innerHTML = estado.alumnos.map((a) => `
    <tr><td>${a.id}</td><td>${esc(a.nombres)}</td><td>${esc(a.dni)}</td>
    <td>${esc(a.telefono)}</td><td>${esc(a.email)}</td><td>${esc(a.carrera_objetivo)}</td></tr>`).join("")
    || `<tr><td colspan="6" class="vacio">Aún no hay alumnos registrados.</td></tr>`;
}

$("#form-alumno").addEventListener("submit", async (e) => {
  e.preventDefault();
  try {
    const a = await api("/api/alumnos", { method: "POST", body: JSON.stringify(datosDe(e.target)) });
    aviso(`Alumno ${a.nombres} registrado (ID ${a.id})`);
    e.target.reset();
    await cargarAlumnos();
  } catch (err) { aviso(err.message, "error"); }
});

// ---------- Matrículas ----------
function llenarSelects() {
  const opAlumnos = estado.alumnos.map((a) => `<option value="${a.id}">${esc(a.nombres)} · DNI ${esc(a.dni)}</option>`).join("");
  $("#sel-alumno").innerHTML = opAlumnos || `<option value="">Registra un alumno primero</option>`;
  const filtro = $("#filtro-alumno").value;
  $("#filtro-alumno").innerHTML = `<option value="">Todos los alumnos</option>` + opAlumnos;
  $("#filtro-alumno").value = filtro;
  $("#sel-curso").innerHTML = estado.cursos.map((c) =>
    `<option value="${c.id}">${esc(c.nombre)} · ${c.vacantes} vacante(s) · ${soles(c.precio)}</option>`).join("");
}

async function cargarMatriculas() {
  const filtro = $("#filtro-alumno").value;
  const lista = await api("/api/matriculas" + (filtro ? `?alumno_id=${encodeURIComponent(filtro)}` : ""));
  const nombreAlumno = (id) => estado.alumnos.find((a) => a.id === id)?.nombres ?? `Alumno #${id}`;
  const nombreCurso = (id) => estado.cursos.find((c) => c.id === id)?.nombre ?? `Curso #${id}`;
  $("#tabla-matriculas").innerHTML = lista.map((m) => `
    <tr class="${m.estado === "ANULADA" ? "anulada" : ""}">
      <td>${m.id}</td><td>${esc(nombreAlumno(m.alumno_id))}</td><td>${esc(nombreCurso(m.curso_id))}</td>
      <td>${soles(m.monto)}</td>
      <td><span class="estado ${m.estado.toLowerCase()}">${m.estado}</span></td>
      <td>${new Date(m.creado_en).toLocaleString("es-PE")}</td>
      <td>${m.estado === "ACTIVA" ? `<button class="btn peligro" data-anular="${m.id}">Anular</button>` : ""}</td>
    </tr>`).join("") || `<tr><td colspan="7" class="vacio">Sin matrículas.</td></tr>`;
}

$("#form-matricula").addEventListener("submit", async (e) => {
  e.preventDefault();
  const d = datosDe(e.target);
  try {
    const m = await api("/api/matriculas", {
      method: "POST",
      body: JSON.stringify({ alumno_id: Number(d.alumno_id), curso_id: Number(d.curso_id) }),
    });
    aviso(`${m.mensaje} (matrícula #${m.id}, ${soles(m.monto)})`);
    await cargarTodo();
  } catch (err) { aviso(err.message, "error"); }
});

$("#tabla-matriculas").addEventListener("click", async (e) => {
  const id = e.target.dataset.anular;
  if (!id || !confirm(`¿Anular la matrícula #${id}? Se liberará el cupo.`)) return;
  try {
    await api(`/api/matriculas/${id}/anular`, { method: "POST" });
    aviso(`Matrícula #${id} anulada, cupo liberado`);
    await cargarTodo();
  } catch (err) { aviso(err.message, "error"); }
});

$("#filtro-alumno").addEventListener("change", () => cargarMatriculas().catch((e) => aviso(e.message, "error")));

// ---------- Versiones (pie de página): demuestra el CI/CD ----------
async function cargarVersiones() {
  const svcs = ["alumnos", "cursos", "matriculas"];
  const partes = await Promise.all(svcs.map(async (s) => {
    try { return `${s} ${(await api(`/api/${s}/health`)).version}`; }
    catch { return `${s} ✖`; }
  }));
  $("#versiones").textContent = partes.join(" · ");
}

// ---------- Carga inicial ----------
async function cargarTodo() {
  try {
    await Promise.all([cargarCursos(), cargarAlumnos()]);
    llenarSelects();
    await cargarMatriculas();
  } catch (err) { aviso(err.message, "error"); }
}

cargarTodo();
cargarVersiones();
