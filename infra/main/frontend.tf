# Frontend estático: S3 privado + CloudFront con OAC (solo con enable_cloudfront = true).
# Cuando alb_ready = true, CloudFront agrega el ALB como segundo origen para /api/* (un solo dominio).
# AWS Academy Learner Lab niega CloudFront: con enable_cloudfront = false el frontend corre en EKS
# (k8s/base/frontend.yaml) y el ALB sirve "/" y "/api/*" bajo su propio DNS.

data "aws_caller_identity" "actual" {}

locals {
  frontend_dir = "${path.module}/../../frontend"
  content_types = {
    html = "text/html; charset=utf-8"
    css  = "text/css; charset=utf-8"
    js   = "application/javascript; charset=utf-8"
    json = "application/json"
    svg  = "image/svg+xml"
    png  = "image/png"
    ico  = "image/x-icon"
  }
  frontend_files = var.enable_cloudfront ? [for f in fileset(local.frontend_dir, "*.{html,css,js}") : f] : []
}

resource "aws_s3_bucket" "frontend" {
  count = var.enable_cloudfront ? 1 : 0

  bucket        = "${var.nombre}-frontend-${data.aws_caller_identity.actual.account_id}"
  force_destroy = true
}

resource "aws_s3_bucket_public_access_block" "frontend" {
  count = var.enable_cloudfront ? 1 : 0

  bucket                  = aws_s3_bucket.frontend[0].id
  block_public_acls       = true
  block_public_policy     = true
  ignore_public_acls      = true
  restrict_public_buckets = true
}

resource "aws_s3_object" "frontend" {
  for_each = toset(local.frontend_files)

  bucket        = aws_s3_bucket.frontend[0].id
  key           = each.value
  source        = "${local.frontend_dir}/${each.value}"
  etag          = filemd5("${local.frontend_dir}/${each.value}")
  content_type  = lookup(local.content_types, reverse(split(".", each.value))[0], "application/octet-stream")
  cache_control = "max-age=60" # cambios visibles en ~1 minuto sin invalidar la caché
}

resource "aws_cloudfront_origin_access_control" "frontend" {
  count = var.enable_cloudfront ? 1 : 0

  name                              = "${var.nombre}-oac"
  origin_access_control_origin_type = "s3"
  signing_behavior                  = "always"
  signing_protocol                  = "sigv4"
}

# Solo esta distribución de CloudFront puede leer el bucket
resource "aws_s3_bucket_policy" "frontend" {
  count = var.enable_cloudfront ? 1 : 0

  bucket = aws_s3_bucket.frontend[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "AllowCloudFrontOAC"
      Effect    = "Allow"
      Principal = { Service = "cloudfront.amazonaws.com" }
      Action    = "s3:GetObject"
      Resource  = "${aws_s3_bucket.frontend[0].arn}/*"
      Condition = { StringEquals = { "AWS:SourceArn" = aws_cloudfront_distribution.cdn[0].arn } }
    }]
  })
}

# ALB creado por el Ingress (AWS Load Balancer Controller): solo se busca cuando alb_ready = true
data "aws_lb" "alb" {
  count = var.alb_ready ? 1 : 0
  name  = var.alb_name
}

# Políticas administradas de CloudFront por ID (son fijos y globales en AWS).
# No se buscan con data sources porque el Learner Lab niega cloudfront:ListCachePolicies.
locals {
  cf_cache_optimizada         = "658327ea-f89d-4fab-a63d-7e88639e58f6" # Managed-CachingOptimized
  cf_sin_cache                = "4135ea2d-6df8-44a3-9df3-4b5a84be39ad" # Managed-CachingDisabled
  cf_todo_menos_host_cabecera = "b689b0a8-53d0-40ab-baf2-68738e2966ac" # Managed-AllViewerExceptHostHeader (query strings, cabeceras y cookies)
}

resource "aws_cloudfront_distribution" "cdn" {
  count = var.enable_cloudfront ? 1 : 0

  enabled             = true
  comment             = "PreU Cumbre - frontend + API"
  default_root_object = "index.html"
  price_class         = "PriceClass_100"

  origin {
    origin_id                = "s3-frontend"
    domain_name              = aws_s3_bucket.frontend[0].bucket_regional_domain_name
    origin_access_control_id = aws_cloudfront_origin_access_control.frontend[0].id
  }

  dynamic "origin" {
    for_each = data.aws_lb.alb
    content {
      origin_id   = "alb-api"
      domain_name = origin.value.dns_name
      custom_origin_config {
        http_port              = 80
        https_port             = 443
        origin_protocol_policy = "http-only"
        origin_ssl_protocols   = ["TLSv1.2"]
        origin_read_timeout    = 30
      }
    }
  }

  default_cache_behavior {
    target_origin_id       = "s3-frontend"
    viewer_protocol_policy = "redirect-to-https"
    allowed_methods        = ["GET", "HEAD"]
    cached_methods         = ["GET", "HEAD"]
    cache_policy_id        = local.cf_cache_optimizada
    compress               = true
  }

  # /api/* -> ALB, sin caché y con todos los métodos
  dynamic "ordered_cache_behavior" {
    for_each = data.aws_lb.alb
    content {
      path_pattern             = "/api/*"
      target_origin_id         = "alb-api"
      viewer_protocol_policy   = "redirect-to-https"
      allowed_methods          = ["GET", "HEAD", "OPTIONS", "PUT", "POST", "PATCH", "DELETE"]
      cached_methods           = ["GET", "HEAD"]
      cache_policy_id          = local.cf_sin_cache
      origin_request_policy_id = local.cf_todo_menos_host_cabecera
      compress                 = true
    }
  }

  restrictions {
    geo_restriction { restriction_type = "none" }
  }

  viewer_certificate {
    cloudfront_default_certificate = true
  }
}
