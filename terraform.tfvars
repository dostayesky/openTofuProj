# ─────────────────────────────────────────────────────────────
# terraform.tfvars  –  edit these values before running tofu apply
# ─────────────────────────────────────────────────────────────

# AWS region to deploy in (change on demo day as instructed)
region = "ap-southeast-1"

# Primary AZ (must be inside the region above)
availability_zone = "us-west-1a"

# Secondary AZ for RDS subnet group requirement
availability_zone_b = "us-west-1c"

# Ubuntu Server 24.04 LTS (HVM) AMI ID for the selected region
# Find yours at: https://cloud-images.ubuntu.com/locator/ec2/
# ap-southeast-1 (Singapore): ami-0497a974f8d5dcef8   ← update if needed
ami_id = "06b527a1e4cb6f265"

# Must be globally unique across all of AWS
bucket_name = "wordpress-yourname-2024"

# WordPress admin email
wp_admin_email = "admin@example.com"
