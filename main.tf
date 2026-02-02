# configure aws provider
provider "aws" {
  region  = "eu-central-1"
}

data "aws_availability_zones" "available" {}

variable "vpc_cidr_block" { }
variable "subnet_1__cidr_block" { }
variable "env_prefix" { }
variable "avail_zone" {
  type        = string
  default     = ""
  description = "Availability zone (e.g. eu-central-1a). If empty, first available AZ is used."
}
variable "my_ip" {}

data "aws_ami" "amazon_linux_image" {
  most_recent = true
  owners      = ["amazon"]

  filter {
    name   = "name"
    values = ["ubuntu-minimal/images/hvm-ssd-gp3/ubuntu-*"]
  }
  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }
}
output "ami-id" {
  value = data.aws_ami.amazon_linux_image.id
}

resource "aws_vpc" "myvpc-vpc" {
  cidr_block = var.vpc_cidr_block
  tags = {
    Name = "${var.env_prefix}-vpc"
  }
}
resource "aws_internet_gateway" "myvpc-igw" {
  vpc_id = aws_vpc.myvpc-vpc.id
  tags = {
    Name = "${var.env_prefix}-igw"
  }
}
resource "aws_subnet" "myapp-subnet-1" {
  vpc_id = aws_vpc.myvpc-vpc.id
  cidr_block = var.subnet_1__cidr_block
  availability_zone = var.avail_zone != "" ? var.avail_zone : data.aws_availability_zones.available.names[0]
  tags = {
    Name = "${var.env_prefix}-subnet-1"
  }
}

resource "aws_route_table" "myapp-route-table" {
  vpc_id = aws_vpc.myvpc-vpc.id  

  route {
    cidr_block = "0.0.0.0/0"
    gateway_id = aws_internet_gateway.myvpc-igw.id
  }
  tags = {
    Name = "${var.env_prefix}-route-table"
  }
}
resource "tls_private_key" "ec2_key" {
  algorithm = "RSA"
  rsa_bits  = 4096
}
resource "aws_route_table_association" "public_subnet_assoc" {
  subnet_id      = aws_subnet.myapp-subnet-1.id
  route_table_id = aws_route_table.myapp-route-table.id
}



resource "aws_security_group" "myapp-sg" {
  name        = "myapp-sg"
  description = "Allow inbound HTTP and SSH"
  vpc_id      = aws_vpc.myvpc-vpc.id

  ingress {
    from_port   = 22
    to_port     = 22
    protocol    = "tcp"
    cidr_blocks = [var.my_ip]
  }

  ingress {
    from_port   = 8080
    to_port     = 8080
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = {
    Name = "${var.env_prefix}-sg"
  }
}

resource "aws_key_pair" "ec2_key" {
  key_name   = "myapp-key"
  public_key = tls_private_key.ec2_key.public_key_openssh
}     
output "server-my_ip" {
  value = aws_instance.myapp-server.public_ip
}
resource "local_file" "private_key" {
  content         = tls_private_key.ec2_key.private_key_pem
  filename        = "${path.module}/my-ec2-key.pem"
  file_permission = "0400"
}
resource "aws_instance" "myapp-server" {
  ami           = data.aws_ami.amazon_linux_image.id
  instance_type = "t3.micro"
  subnet_id     = aws_subnet.myapp-subnet-1.id
  key_name      = aws_key_pair.ec2_key.key_name
  vpc_security_group_ids = [aws_security_group.myapp-sg.id]
  associate_public_ip_address = true

  user_data = <<-EOF
              #!/bin/bash
              apt-get update
              apt-get install -y docker.io
              systemctl start docker
              usermod -aG docker ubuntu
              systemctl enable docker
              systemctl restart docker
              docker run -d -p 8080:80 --name mynginx nginx
              EOF

  tags = {
    Name = "my-ec2"
  }
}

output "ec2_public_ip" {
  description = "Public IP of the EC2 instance"
  value       = aws_instance.myapp-server.public_ip
}