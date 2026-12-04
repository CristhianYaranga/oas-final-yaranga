# Frontend estático servido por nginx SIN root (uid 101, puerto 8080).
# Se usa en EKS cuando no hay CloudFront (AWS Academy Learner Lab): el ALB envía "/" a este pod
# y "/api/*" a los microservicios, así que todo queda bajo el mismo dominio.
FROM nginxinc/nginx-unprivileged:1.27-alpine
COPY index.html app.js styles.css /usr/share/nginx/html/
EXPOSE 8080
