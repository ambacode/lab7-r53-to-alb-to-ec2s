# Provider

provider "aws" {
  region = "us-east-1"
}

# Variables
# These variables need to be manually defined in terraform.tfvars so make sure to do that

variable "domain_name" {
  description = "Your registered domain name"
  type        = string
}

variable "subdomain_name" {
  description = "The subdomain for the web servers (likely www)"
  type        = string
}

data "aws_availability_zones" "available" {
  state = "available"
}

# 2. Networking (VPC, Subnets, etc.)

# Create a new VPC (we're not using the default VPC)

resource "aws_vpc" "main" {
  cidr_block = "10.0.0.0/16"
  tags = {
    Name = "main-vpc"
  }
}

# Create two public subnets in different AZs
# Note: An ALB requires subnets in at least two different AZs.

# public subnet 1 in AZ 1

resource "aws_subnet" "public_a" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.1.0/24"
  availability_zone       = data.aws_availability_zones.available.names[0]
  map_public_ip_on_launch = true # Instances in this subnet get a public IP

  tags = {
    Name = "public-subnet-a"
  }
}

# public subnet 2 in AZ 2

resource "aws_subnet" "public_b" {
  vpc_id                  = aws_vpc.main.id
  cidr_block              = "10.0.2.0/24"
  availability_zone       = data.aws_availability_zones.available.names[1]
  map_public_ip_on_launch = true

  tags = {
    Name = "public-subnet-b"
  }
}

# Create an Internet Gateway and attach it to the VPC

resource "aws_internet_gateway" "gw" {
  vpc_id = aws_vpc.main.id

  tags = {
    Name = "main-igw"
  }
}

# Create a public route table

resource "aws_route_table" "public" {
  vpc_id = aws_vpc.main.id

  route {
    cidr_block = "0.0.0.0/0" # Route all traffic to IGW
    gateway_id = aws_internet_gateway.gw.id
  }

  tags = {
    Name = "public-route-table"
  }
}

# Associate the route table with our subnets

resource "aws_route_table_association" "a" {
  subnet_id      = aws_subnet.public_a.id
  route_table_id = aws_route_table.public.id
}

resource "aws_route_table_association" "b" {
  subnet_id      = aws_subnet.public_b.id
  route_table_id = aws_route_table.public.id
}


# 3. Security Groups

# SG for ALB

resource "aws_security_group" "alb_sg" {
  name        = "alb-sg"
  description = "Allow HTTP inbound traffic for ALB"
  vpc_id      = aws_vpc.main.id

  ingress {
    from_port   = 80
    to_port     = 80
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
    Name = "ALB Security Group"
  }
}

# SG for EC2 web servers

resource "aws_security_group" "web_sg" {
  name        = "web-server-sg"
  description = "Allow HTTP from ALB"
  vpc_id      = aws_vpc.main.id

  ingress {
    description     = "Allow HTTP from ALB"
    from_port       = 80
    to_port         = 80
    protocol        = "tcp"
    security_groups = [aws_security_group.alb_sg.id]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
  tags = {
    Name = "Web Server Security Group"
  }
}

# 4. EC2 Instances

data "aws_ami" "amazon_linux_2" {
  most_recent = true
  owners      = ["amazon"]
  filter {
    name   = "name"
    values = ["amzn2-ami-hvm-*-x86_64-gp2"]
  }
}

resource "aws_instance" "web_server" {
  count           = 2
  ami             = data.aws_ami.amazon_linux_2.id
  instance_type   = "t2.micro"
  security_groups = [aws_security_group.web_sg.id]

  subnet_id = count.index == 0 ? aws_subnet.public_a.id : aws_subnet.public_b.id
  # ^ if instance ID = 0 (first) then use first subnet, else ID !=0 use second subnet

  user_data = <<-EOF
              #!/bin/bash
              sudo yum update -y
              sudo yum install -y httpd
              sudo systemctl start httpd
              sudo systemctl enable httpd
              sudo rm /etc/httpd/conf.d/welcome.conf
              INSTANCE_ID=$(curl -s http://169.254.169.254/latest/meta-data/instance-id)
              echo "<h1>Hello from Web Server ${count.index + 1}</h1><p>Instance ID: $INSTANCE_ID</p>" | sudo tee /var/www/html/index.html
              sudo systemctl restart httpd
              EOF
# ^ You wouldn't want to display your instance ID in a production environment but for a lab it's ok to use to verify it's working correctly. Also the web server will be destroyed when the lab is complete and the IDs will be irrelevant to anyone then.
  tags = {
    Name = "Web Server ${count.index + 1}"
  }
}

# 5. Application Load Balancer

resource "aws_lb" "main" {
  name               = "web-app-lb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.alb_sg.id]
  subnets = [aws_subnet.public_a.id, aws_subnet.public_b.id]

  tags = {
    Name = "Web App LB"
  }
}

resource "aws_lb_target_group" "main" {
  name     = "web-app-tg"
  port     = 80
  protocol = "HTTP"
  vpc_id   = aws_vpc.main.id

  health_check {
    path = "/"
  }
  tags = {
    Name = "Web App TG"
  }
}

resource "aws_lb_target_group_attachment" "web_server" {
  count            = length(aws_instance.web_server) # this will = 2 so will create 2 attachments
  target_group_arn = aws_lb_target_group.main.arn
  target_id        = aws_instance.web_server[count.index].id # specifies both instances
  port             = 80
}

resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.main.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.main.arn
  }
}

# 6. Route 53

resource "aws_route53_zone" "primary" {
  name = var.domain_name
  tags = {
    Name = "Primary Hosted Zone for ${var.domain_name}"
  }
}

resource "aws_route53_record" "www" {
  zone_id = aws_route53_zone.primary.zone_id
  name    = "${var.subdomain_name}.${var.domain_name}" # aka www.yourdomain.com
  type    = "A"

  alias {
    name                   = aws_lb.main.dns_name
    zone_id                = aws_lb.main.zone_id
    evaluate_target_health = true
  }
}


# 7. Outputs

output "name_servers" {
  description = "Name servers for the Route 53 hosted zone. Update these in your domain registrar."
  value       = aws_route53_zone.primary.name_servers
}

output "alb_dns_name" {
  description = "The public DNS name of the Application Load Balancer"
  value       = aws_lb.main.dns_name
}