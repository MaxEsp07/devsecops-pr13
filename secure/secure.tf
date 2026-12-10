terraform {
  required_version = ">= 1.11.0"
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.13"
    }
  }
}

provider "aws" {
  region = "eu-central-1"
}

variable "owner" {
  type = string
}

variable "environment" {
  type = string
}

variable "docs_bucket_name" {
  type = string
}

variable "access_log_bucket_name" {
  description = "Existing, private S3 logging destination in the same account and region."
  type        = string
}

variable "kms_key_arn" {
  type = string
}

variable "vpc_id" {
  type = string
}

variable "app_subnet_id" {
  type = string
}

variable "db_subnet_group_name" {
  type = string
}

variable "load_balancer_security_group_id" {
  type = string
}

variable "load_balancer_target_group_arn" {
  type = string
}

variable "db_monitoring_role_arn" {
  type = string
}

variable "db_password" {
  type      = string
  sensitive = true
  ephemeral = true
}

variable "db_password_version" {
  description = "Increment when rotating the database password."
  type        = number
}

variable "db_final_snapshot_identifier" {
  type = string
}

variable "app_ami_id" {
  type = string
}

variable "app_instance_profile_name" {
  description = "Existing EC2 instance profile with least-privilege application permissions."
  type        = string
}

locals {
  tags = {
    Owner       = var.owner
    Environment = var.environment
  }
}

resource "aws_s3_bucket" "docs" {
  #checkov:skip=CKV_AWS_144:Single-region lab. Versioning is enabled. Owner: platform lead. Review: 2027-01-10.
  bucket = var.docs_bucket_name
  tags   = local.tags
}

resource "aws_s3_bucket_ownership_controls" "docs" {
  bucket = aws_s3_bucket.docs.id
  rule {
    object_ownership = "BucketOwnerEnforced"
  }
}

resource "aws_s3_bucket_public_access_block" "docs" {
  bucket                  = aws_s3_bucket.docs.id
  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

resource "aws_s3_bucket_server_side_encryption_configuration" "docs" {
  bucket = aws_s3_bucket.docs.id
  rule {
    apply_server_side_encryption_by_default {
      sse_algorithm     = "aws:kms"
      kms_master_key_id = var.kms_key_arn
    }
    bucket_key_enabled = true
  }
}

resource "aws_s3_bucket_versioning" "docs" {
  bucket = aws_s3_bucket.docs.id
  versioning_configuration {
    status = "Enabled"
  }
}

resource "aws_s3_bucket_logging" "docs" {
  bucket        = aws_s3_bucket.docs.id
  target_bucket = var.access_log_bucket_name
  target_prefix = "college-docs/"
}

resource "aws_s3_bucket_notification" "docs" {
  bucket      = aws_s3_bucket.docs.id
  eventbridge = true
}

resource "aws_s3_bucket_lifecycle_configuration" "docs" {
  bucket     = aws_s3_bucket.docs.id
  depends_on = [aws_s3_bucket_versioning.docs]
  rule {
    id     = "abort-incomplete-uploads"
    status = "Enabled"
    filter {}
    abort_incomplete_multipart_upload {
      days_after_initiation = 7
    }
  }
}

resource "aws_s3_bucket_policy" "docs" {
  bucket     = aws_s3_bucket.docs.id
  depends_on = [aws_s3_bucket_public_access_block.docs]
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Sid       = "DenyInsecureTransport"
      Effect    = "Deny"
      Principal = "*"
      Action    = "s3:*"
      Resource  = [aws_s3_bucket.docs.arn, "${aws_s3_bucket.docs.arn}/*"]
      Condition = { Bool = { "aws:SecureTransport" = "false" } }
    }]
  })
}

resource "aws_security_group" "web" {
  name        = "web-sg"
  description = "Private web tier behind the public HTTPS load balancer"
  vpc_id      = var.vpc_id
  tags        = local.tags

  ingress {
    description     = "HTTPS from the load balancer"
    from_port       = 443
    to_port         = 443
    protocol        = "tcp"
    security_groups = [var.load_balancer_security_group_id]
  }
  ingress {
    description = "SSH from the administration network"
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = ["10.0.5.0/24"]
  }
  egress {
    description = "HTTPS to private service endpoints"
    from_port   = 443
    to_port     = 443
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }
  egress {
    description = "MySQL to the private database tier"
    from_port   = 3306
    to_port     = 3306
    protocol    = "tcp"
    cidr_blocks = ["10.0.0.0/16"]
  }
}

resource "aws_security_group" "db" {
  name        = "db-sg"
  description = "MySQL from the web tier only"
  vpc_id      = var.vpc_id
  tags        = local.tags

  ingress {
    description     = "MySQL from the application"
    from_port       = 3306
    to_port         = 3306
    protocol        = "tcp"
    security_groups = [aws_security_group.web.id]
  }
  egress = []
}

resource "aws_db_instance" "main" {
  identifier                          = "college-portal-db"
  engine                              = "mysql"
  instance_class                      = "db.t3.micro"
  allocated_storage                   = 20
  username                            = "portal_admin"
  password_wo                         = var.db_password
  password_wo_version                 = var.db_password_version
  iam_database_authentication_enabled = true
  db_subnet_group_name                = var.db_subnet_group_name
  vpc_security_group_ids              = [aws_security_group.db.id]
  publicly_accessible                 = false
  storage_encrypted                   = true
  kms_key_id                          = var.kms_key_arn
  backup_retention_period             = 7
  skip_final_snapshot                 = false
  final_snapshot_identifier           = var.db_final_snapshot_identifier
  copy_tags_to_snapshot               = true
  deletion_protection                 = true
  multi_az                            = true
  auto_minor_version_upgrade          = true
  monitoring_interval                 = 60
  monitoring_role_arn                 = var.db_monitoring_role_arn
  enabled_cloudwatch_logs_exports     = ["error", "general", "slowquery"]
  performance_insights_enabled        = true
  performance_insights_kms_key_id     = var.kms_key_arn
  tags                                = local.tags
}

resource "aws_instance" "web" {
  ami                         = var.app_ami_id
  instance_type               = "t3.micro"
  iam_instance_profile        = var.app_instance_profile_name
  subnet_id                   = var.app_subnet_id
  vpc_security_group_ids      = [aws_security_group.web.id]
  associate_public_ip_address = false
  ebs_optimized               = true
  monitoring                  = true
  tags                        = local.tags
  volume_tags                 = local.tags

  metadata_options {
    http_endpoint               = "enabled"
    http_tokens                 = "required"
    http_put_response_hop_limit = 1
  }
  root_block_device {
    encrypted  = true
    kms_key_id = var.kms_key_arn
  }
}

resource "aws_lb_target_group_attachment" "web" {
  target_group_arn = var.load_balancer_target_group_arn
  target_id        = aws_instance.web.id
  port             = 443
}
