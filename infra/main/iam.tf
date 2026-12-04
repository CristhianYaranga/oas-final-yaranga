# AWS Academy Learner Lab: NO se pueden crear usuarios, roles, políticas, instance profiles
# ni proveedores OIDC. Se reutiliza el rol que ya existe en la cuenta del lab.
# (En una cuenta propia aquí irían el rol del clúster, el de los nodos, Pod Identity y el OIDC de GitHub.)
data "aws_iam_role" "lab" {
  name = "LabRole"
}
