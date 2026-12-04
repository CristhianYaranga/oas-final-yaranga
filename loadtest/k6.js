// Prueba de carga de PreU Cumbre (unos 3.5 minutos) para demostrar el HPA de matriculas-svc.
//
// Uso:
//   k6 run -e BASE_URL=$(terraform -chdir=infra/main output -raw app_url) loadtest/k6.js
//   (sin k6 instalado) docker run --rm -i -e BASE_URL=http://precumbre-alb-xxxx.us-east-1.elb.amazonaws.com grafana/k6 run - < loadtest/k6.js
// En otra terminal, durante la prueba:
//   kubectl -n precumbre get hpa matriculas-svc -w
//
// Comando equivalente con hey (yay -S hey-bin), 3 minutos a 50 conexiones concurrentes:
//   hey -z 3m -c 50 "$BASE_URL/api/matriculas"
//   hey -z 3m -c 20 "$BASE_URL/api/cursos"        # en paralelo, en otra terminal
import http from "k6/http";
import { check, sleep } from "k6";

const BASE_URL = (__ENV.BASE_URL || "http://localhost:8080").replace(/\/$/, "");

export const options = {
  // Rampa: sube a 20 y luego a 60 usuarios virtuales, se mantiene y baja (~3.5 min)
  stages: [
    { duration: "30s", target: 20 },
    { duration: "60s", target: 60 },
    { duration: "90s", target: 60 },
    { duration: "30s", target: 0 },
  ],
  thresholds: {
    http_req_failed: ["rate<0.02"],      // menos del 2 % de errores
    http_req_duration: ["p(95)<1500"],   // p95 por debajo de 1.5 s
  },
};

export default function () {
  // matriculas-svc es el servicio con HPA: recibe el doble de tráfico
  const m = http.get(`${BASE_URL}/api/matriculas`, { tags: { svc: "matriculas" } });
  check(m, { "matriculas 200": (r) => r.status === 200 });

  const m2 = http.get(`${BASE_URL}/api/matriculas?alumno_id=1`, { tags: { svc: "matriculas" } });
  check(m2, { "historial 200": (r) => r.status === 200 });

  const c = http.get(`${BASE_URL}/api/cursos`, { tags: { svc: "cursos" } });
  check(c, { "cursos 200": (r) => r.status === 200 });

  sleep(0.2);
}
