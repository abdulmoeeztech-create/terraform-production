# Private subnet group for the PostgreSQL database
resource "aws_db_subnet_group" "app" {
  name        = "${var.project_name}-${var.environment}-db-subnet-group"
  description = "Private database subnets for Infra2Agent"

  subnet_ids = module.vpc.private_db_subnet_ids

  tags = {
    Name        = "${var.project_name}-${var.environment}-db-subnet-group"
    Environment = var.environment
    Project     = var.project_name
    ManagedBy   = var.managed_by
    Purpose     = "LearningLab"
  }
}

# Database security group
resource "aws_security_group" "db" {
  name        = "${var.project_name}-${var.environment}-db-sg"
  description = "PostgreSQL access from application instances only"
  vpc_id      = module.vpc.vpc_id

  tags = {
    Name        = "${var.project_name}-${var.environment}-db-sg"
    Environment = var.environment
    Project     = var.project_name
    ManagedBy   = var.managed_by
    Purpose     = "LearningLab"
  }
}

# Permit PostgreSQL connections only from the application tier
resource "aws_vpc_security_group_ingress_rule" "db_from_app" {
  security_group_id            = aws_security_group.db.id
  referenced_security_group_id = aws_security_group.app.id

  description = "PostgreSQL access from application instances"
  ip_protocol = "tcp"
  from_port   = 5432
  to_port     = 5432
}

# Allow application instances to connect to PostgreSQL
resource "aws_vpc_security_group_egress_rule" "app_to_db" {
  security_group_id            = aws_security_group.app.id
  referenced_security_group_id = aws_security_group.db.id

  description = "PostgreSQL access to the private RDS database"
  ip_protocol = "tcp"
  from_port   = 5432
  to_port     = 5432
}
# Customer-managed key used for encryption, resolved by alias
data "aws_kms_key" "infra2agent" {
  key_id = "alias/infra2agent-ebs"
}
# Multi-AZ PostgreSQL database
resource "aws_db_instance" "app" {
  identifier = "${var.project_name}-${var.environment}-postgres"

  engine         = "postgres"
  engine_version = "16.15"
  instance_class = "db.t3.micro"

  db_name  = "infra2agent"
  username = "dbadmin"

  manage_master_user_password = true

  allocated_storage     = 20
  max_allocated_storage = 100
  storage_type          = "gp3"
  storage_encrypted     = true
  kms_key_id            = data.aws_kms_key.infra2agent.arn

  db_subnet_group_name   = aws_db_subnet_group.app.name
  vpc_security_group_ids = [aws_security_group.db.id]

  publicly_accessible = false
  port                = 5432
  multi_az            = true

  backup_retention_period = var.db_backup_retention_period
  copy_tags_to_snapshot   = true

  auto_minor_version_upgrade  = true
  allow_major_version_upgrade = false
  apply_immediately           = var.db_apply_immediately

  deletion_protection       = var.db_deletion_protection
  skip_final_snapshot       = false
  final_snapshot_identifier = var.db_final_snapshot_identifier

  tags = {
    Name        = "${var.project_name}-${var.environment}-postgres"
    Environment = var.environment
    Project     = var.project_name
    ManagedBy   = var.managed_by
    Purpose     = "LearningLab"
  }

  lifecycle {
    ignore_changes = [engine_version]
  }
}