# ─────────────────────────────────────────────────────────────
# terraform.tfvars  –  edit these values before running tofu apply
# ─────────────────────────────────────────────────────────────

# AWS region to deploy in (change on demo day as instructed)
region = "ap-southeast-1"

# Primary AZ (must be inside the region above)
availability_zone = "ap-southeast-1a"

# Secondary AZ for RDS subnet group requirement
availability_zone_b = "ap-southeast-1b"

# Ubuntu Server 24.04 LTS (HVM) AMI ID for the selected region
# Find yours at: https://cloud-images.ubuntu.com/locator/ec2/
# ap-southeast-1 (Singapore): ami-0497a974f8d5dcef8   ← update if needed
ami_id = "ami-0ed0867532b47cc2c"

# Must be globally unique across all of AWS
bucket_name = "wordpres-metus-2024"

# WordPress admin email
wp_admin_email = "admin@example.com"
