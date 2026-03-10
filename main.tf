terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region
}

# ─────────────────────────────────────────
# VPC
# ─────────────────────────────────────────
resource "aws_vpc" "main" {
  cidr_block           = "172.16.0.0/16"
  enable_dns_support   = true
  enable_dns_hostnames = true
  tags = { Name = "wordpress-vpc" }
}

# ─────────────────────────────────────────
# Subnets  (3 subnets as required)
# ─────────────────────────────────────────
resource "aws_subnet" "app_inet" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "172.16.0.0/24"
  availability_zone       = var.availability_zone
  map_public_ip_on_launch = false
  tags = { Name = "Public subnet App-Inet" }
}

resource "aws_subnet" "app_db_a" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "172.16.1.0/24"
  availability_zone = var.availability_zone
  tags = { Name = "Private subnet App-DB A" }
}

resource "aws_subnet" "app_db_b" {
  vpc_id            = aws_vpc.main.id
  cidr_block        = "172.16.2.0/24"
  availability_zone = var.availability_zone_b
  tags = { Name = "Private subnet App-DB B" }
}

# ─────────────────────────────────────────
# Internet Gateway + Route Table (public)
# ─────────────────────────────────────────
resource "aws_internet_gateway" "igw" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "wordpress-igw" }
}

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id
  tags   = { Name = "public-rt" }
}

resource "aws_route" "default_route" {
  route_table_id         = aws_route_table.public.id
  destination_cidr_block = "0.0.0.0/0"
  gateway_id             = aws_internet_gateway.igw.id
}

resource "aws_route_table_association" "app_inet" {
  subnet_id      = aws_subnet.app_inet.id
  route_table_id = aws_route_table.public.id
}

# ─────────────────────────────────────────
# Security Groups
# ─────────────────────────────────────────

# EC2 (App) – public interface
resource "aws_security_group" "app_public" {
  name        = "app-public-sg"
  description = "Allow HTTP/HTTPS/SSH from internet"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "HTTP"
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    description = "HTTPS"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  ingress {
    description = "SSH"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "app-public-sg" }
}

# EC2 (App) – private interface (talks to RDS)
resource "aws_security_group" "app_private" {
  name        = "app-private-sg"
  description = "App private NIC - outbound to DB"
  vpc_id      = aws_vpc.main.id

  egress {
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = [aws_subnet.app_db_a.cidr_block]
  }
  tags = { Name = "app-private-sg" }
}

# RDS – only from app private subnet
resource "aws_security_group" "db" {
  name        = "db-sg"
  description = "Allow MariaDB only from app private subnet"
  vpc_id      = aws_vpc.main.id

  ingress {
    description = "MariaDB from app subnet"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = [aws_subnet.app_db_a.cidr_block]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = { Name = "db-sg" }
}

# ─────────────────────────────────────────
# Elastic Network Interfaces (2 NICs for EC2)
# ─────────────────────────────────────────
resource "aws_network_interface" "app_public_nic" {
  subnet_id       = aws_subnet.app_inet.id
  security_groups = [aws_security_group.app_public.id]
  tags            = { Name = "app-public-nic" }
}

resource "aws_network_interface" "app_private_nic" {
  subnet_id       = aws_subnet.app_db_a.id
  security_groups = [aws_security_group.app_private.id]
  tags            = { Name = "app-private-nic" }
}

# ─────────────────────────────────────────
# Elastic IP
# ─────────────────────────────────────────
resource "aws_eip" "wordpress_ip" {
  domain                    = "vpc"
  network_interface         = aws_network_interface.app_public_nic.id
  associate_with_private_ip = aws_network_interface.app_public_nic.private_ip
  depends_on                = [aws_internet_gateway.igw]
  tags                      = { Name = "wordpress-eip" }
}

# ─────────────────────────────────────────
# IAM Role for EC2 → S3
# ─────────────────────────────────────────
resource "aws_iam_role" "wordpress_s3_role" {
  name = "wordpress-s3-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Service = "ec2.amazonaws.com" }
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_policy" "s3_wordpress_policy" {
  name        = "wordpress-s3-policy"
  description = "Allow WordPress EC2 to access its S3 bucket"
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Effect = "Allow"
        Action = [
          "s3:PutObject",
          "s3:GetObject",
          "s3:DeleteObject",
          "s3:ListBucket",
          "s3:GetBucketLocation",
          "s3:PutObjectAcl"
        ]
        Resource = [
          "arn:aws:s3:::${var.bucket_name}",
          "arn:aws:s3:::${var.bucket_name}/*"
        ]
      }
    ]
  })
}

resource "aws_iam_role_policy_attachment" "s3_attach" {
  role       = aws_iam_role.wordpress_s3_role.name
  policy_arn = aws_iam_policy.s3_wordpress_policy.arn
}

resource "aws_iam_instance_profile" "wordpress_profile" {
  name = "wordpress-instance-profile"
  role = aws_iam_role.wordpress_s3_role.name
}

# ─────────────────────────────────────────
# S3 Bucket
# ─────────────────────────────────────────
resource "aws_s3_bucket" "wordpress_media" {
  bucket        = var.bucket_name
  force_destroy = true
  tags          = { Name = var.bucket_name }
}

resource "aws_s3_bucket_public_access_block" "wordpress_media" {
  bucket                  = aws_s3_bucket.wordpress_media.id
  block_public_acls       = false
  block_public_policy     = false
  ignore_public_acls      = false
  restrict_public_buckets = false
}

resource "aws_s3_bucket_ownership_controls" "wordpress_media" {
  bucket = aws_s3_bucket.wordpress_media.id
  rule {
    object_ownership = "BucketOwnerPreferred"
  }
}

resource "aws_s3_bucket_acl" "wordpress_media" {
  depends_on = [
    aws_s3_bucket_public_access_block.wordpress_media,
    aws_s3_bucket_ownership_controls.wordpress_media,
  ]
  bucket = aws_s3_bucket.wordpress_media.id
  acl    = "public-read"
}

# ─────────────────────────────────────────
# RDS Subnet Group + Instance
# ─────────────────────────────────────────
resource "aws_db_subnet_group" "wordpress" {
  name       = "wordpress-db-subnet-group"
  subnet_ids = [aws_subnet.app_db_a.id, aws_subnet.app_db_b.id]
  tags       = { Name = "wordpress-db-subnet-group" }
}

resource "aws_db_instance" "wordpress_db" {
  identifier             = "wordpress-db"
  engine                 = "mariadb"
  engine_version         = "11.4"          # latest available free-tier; 11.8 not yet on RDS
  instance_class         = "db.t3.micro"
  allocated_storage      = 20
  db_name                = var.db_name
  username               = var.db_user
  password               = var.db_password
  db_subnet_group_name   = aws_db_subnet_group.wordpress.name
  vpc_security_group_ids = [aws_security_group.db.id]
  skip_final_snapshot    = true
  publicly_accessible    = false
  multi_az               = false
  tags                   = { Name = "wordpress-db" }
}

# ─────────────────────────────────────────
# EC2 Instance
# ─────────────────────────────────────────
resource "aws_instance" "wordpress" {
  ami           = var.ami_id
  instance_type = "t2.micro"
  user_data_replace_on_change  = true

  iam_instance_profile = aws_iam_instance_profile.wordpress_profile.name

  network_interface {
    network_interface_id = aws_network_interface.app_public_nic.id
    device_index         = 0
  }
  network_interface {
    network_interface_id = aws_network_interface.app_private_nic.id
    device_index         = 1
  }

  user_data = templatefile("${path.module}/userdata.sh.tpl", {
    db_host        = aws_db_instance.wordpress_db.address
    db_name        = var.db_name
    db_user        = var.db_user
    db_password    = var.db_password
    bucket_name    = var.bucket_name
    region         = var.region
    wp_admin_user  = var.wp_admin_user
    wp_admin_pass  = var.wp_admin_pass
    wp_admin_email = var.wp_admin_email
    eip            = aws_eip.wordpress_ip.public_ip
    instructor_key = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIODaHqtrCOBpfD+meWggDG5gFEqnNDtpxnqQ7xWIfXfL cloud-wordpress"
  })

  tags = { Name = "wordpress-app" }
}
