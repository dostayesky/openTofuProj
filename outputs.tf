output "wordpress_elastic_ip" {
  description = "Elastic IP address of the WordPress instance"
  value       = aws_eip.wordpress_ip.public_ip
}

output "wordpress_url" {
  description = "URL to access WordPress"
  value       = "http://${aws_eip.wordpress_ip.public_ip}"
}

output "wordpress_admin_url" {
  description = "URL to access WordPress admin panel"
  value       = "http://${aws_eip.wordpress_ip.public_ip}/wp-admin"
}

output "s3_bucket_name" {
  description = "S3 bucket used for WordPress media"
  value       = aws_s3_bucket.wordpress_media.bucket
}

output "rds_endpoint" {
  description = "RDS MariaDB endpoint (internal)"
  value       = aws_db_instance.wordpress_db.address
}
