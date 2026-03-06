variable "region" {
  description = "AWS region to deploy resources"
  type        = string
}

variable "availability_zone" {
  description = "Primary availability zone (AZ A)"
  type        = string
}

variable "availability_zone_b" {
  description = "Secondary availability zone (AZ B) – required for RDS subnet group"
  type        = string
}

variable "ami_id" {
  description = "Ubuntu Server 24.04 LTS (HVM) AMI ID for the target region"
  type        = string
}

variable "bucket_name" {
  description = "Globally unique S3 bucket name for WordPress media"
  type        = string
}

variable "db_name" {
  description = "WordPress database name"
  type        = string
  default     = "wordpress"
}

variable "db_user" {
  description = "WordPress database username"
  type        = string
  default     = "wpuser"
}

variable "db_password" {
  description = "WordPress database password"
  type        = string
  sensitive   = true
}

variable "wp_admin_user" {
  description = "WordPress admin username"
  type        = string
  default     = "admin"
}

variable "wp_admin_pass" {
  description = "WordPress admin password"
  type        = string
  sensitive   = true
}

variable "wp_admin_email" {
  description = "WordPress admin email"
  type        = string
  default     = "admin@example.com"
}
