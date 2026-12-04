# Control de costos: AP10 PreU Cumbre

Llena esta tabla cada vez que levantes (`scripts/up.sh`) o destruyas (`scripts/down.sh`) la infraestructura. Saca los créditos de **Billing → Credits** en la consola de AWS.

| Fecha | Horas encendido | Créditos inicio (USD) | Créditos fin (USD) | Notas |
|---|---|---|---|---|
| 2026-12-04 | ~1.1 (10:43 → 11:50) | ver Learner Lab | ver Learner Lab | up.sh (18 min 29 s) + casos de uso + CI/CD + k6/HPA + alarma 5XX + down.sh --todo (14 min 10 s, 38 recursos destruidos). Costo estimado: ~0.25 USD |

## Costo aproximado por hora (us-east-1, referencia)

| Recurso | USD/hora aprox. |
|---|---|
| Plano de control EKS | 0.10 |
| 2 nodos t3.small | 0.042 |
| NAT Gateway (1) | 0.045 + datos |
| ALB | 0.0225 + LCU |
| RDS db.t4g.micro (Single-AZ) | 0.016 |
| CloudFront / S3 / ECR / Secrets Manager / CloudWatch | céntimos |
| **Total estimado** | **~0.23 USD/h** |

> En AWS Academy Learner Lab no hay AWS Budgets: el límite son los créditos del lab (se ven en la página del curso). En una cuenta propia, `enable_budget = true` crea un presupuesto de 10 USD con aviso por correo. **Destruye siempre todo con `scripts/down.sh` al terminar.**
