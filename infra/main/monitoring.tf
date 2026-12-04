# Alertas por correo: SNS + alarmas de CloudWatch (+ presupuesto opcional)
resource "aws_sns_topic" "alertas" {
  name = "${var.nombre}-alertas"
}

# Hay que CONFIRMAR la suscripción desde el correo que llega
resource "aws_sns_topic_subscription" "correo" {
  topic_arn = aws_sns_topic.alertas.arn
  protocol  = "email"
  endpoint  = var.alert_email
}

# (1) CPU de RDS > 70 %
resource "aws_cloudwatch_metric_alarm" "rds_cpu" {
  alarm_name          = "${var.nombre}-rds-cpu-alta"
  alarm_description   = "CPU de RDS PostgreSQL mayor a 70 %"
  namespace           = "AWS/RDS"
  metric_name         = "CPUUtilization"
  dimensions          = { DBInstanceIdentifier = aws_db_instance.postgres.identifier }
  statistic           = "Average"
  period              = 60
  evaluation_periods  = 3
  threshold           = 70
  comparison_operator = "GreaterThanThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alertas.arn]
  ok_actions          = [aws_sns_topic.alertas.arn]
}

# (2) Errores 5XX del ALB (del propio ALB + de los targets) >= 1 en 1 minuto.
# Se prueba con GET /api/cursos/test/error. Solo existe cuando alb_ready = true.
resource "aws_cloudwatch_metric_alarm" "alb_5xx" {
  count = var.alb_ready ? 1 : 0

  alarm_name          = "${var.nombre}-alb-5xx"
  alarm_description   = "El ALB devolvió al menos un 5XX en el último minuto"
  evaluation_periods  = 1
  threshold           = 1
  comparison_operator = "GreaterThanOrEqualToThreshold"
  treat_missing_data  = "notBreaching"
  alarm_actions       = [aws_sns_topic.alertas.arn]
  ok_actions          = [aws_sns_topic.alertas.arn]

  metric_query {
    id          = "total5xx"
    expression  = "FILL(elb5xx, 0) + FILL(target5xx, 0)"
    label       = "5XX totales"
    return_data = true
  }

  metric_query {
    id = "elb5xx"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_ELB_5XX_Count"
      dimensions  = { LoadBalancer = data.aws_lb.alb[0].arn_suffix }
      period      = 60
      stat        = "Sum"
    }
  }

  metric_query {
    id = "target5xx"
    metric {
      namespace   = "AWS/ApplicationELB"
      metric_name = "HTTPCode_Target_5XX_Count"
      dimensions  = { LoadBalancer = data.aws_lb.alb[0].arn_suffix }
      period      = 60
      stat        = "Sum"
    }
  }
}

# Presupuesto mensual de 10 USD con aviso al 80 % (real) y al 100 % (pronóstico).
# Desactivado por defecto: el Learner Lab no permite AWS Budgets (enable_budget = true en una cuenta propia).
resource "aws_budgets_budget" "mensual" {
  count = var.enable_budget ? 1 : 0

  name         = "${var.nombre}-presupuesto"
  budget_type  = "COST"
  limit_amount = var.budget_limit_usd
  limit_unit   = "USD"
  time_unit    = "MONTHLY"

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 80
    threshold_type             = "PERCENTAGE"
    notification_type          = "ACTUAL"
    subscriber_email_addresses = [var.alert_email]
  }

  notification {
    comparison_operator        = "GREATER_THAN"
    threshold                  = 100
    threshold_type             = "PERCENTAGE"
    notification_type          = "FORECASTED"
    subscriber_email_addresses = [var.alert_email]
  }
}
