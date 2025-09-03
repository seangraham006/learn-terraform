# REMEMBER: Run `terraform destroy` when done to avoid charges!

provider "aws" { region = "us-west-2" }

variable "server_port" {
  description = "The port on which the server will run"
  type        = number
  default     = 8080
}

variable "min_instances" {
  description = "Minimum number of instances in the ASG"
  type        = number
  default     = 2
}

variable "max_instances" {
  description = "Maximum number of instances in the ASG"
  type        = number
  default     = 4
}

data "aws_vpc" "default" { default = true }

data "aws_subnets" "default" {
  filter {
    name   = "vpc-id"
    values = [data.aws_vpc.default.id]
  }
}

data "aws_ami" "ubuntu" {
  most_recent = true

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd/ubuntu-jammy-22.04-amd64-server-*"]
  }

  filter {
    name   = "virtualization-type"
    values = ["hvm"]
  }

  owners = ["099720109477"] # Canonical
}

#################################### Application Load Balancer (ALB) ####################################

# This defines the ALB, applies its security group, and makes it accessible from the internet on port 80

# This defines the security group for the ALB
resource "aws_security_group" "alb" {
  name = "terraform-example-alb"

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
}

# This defines the ALB itself
resource "aws_lb" "example_alb" {
  name               = "terraform-asg-example"
  load_balancer_type = "application"
  subnets            = data.aws_subnets.default.ids
  security_groups    = [aws_security_group.alb.id]
}

# This defines the listener for the ALB on port 80
resource "aws_lb_listener" "http" {
  load_balancer_arn = aws_lb.example_alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type = "fixed-response"

    fixed_response {
      content_type = "text/plain"
      message_body = "404: page not found"
      status_code  = "404"
    }
  }
}

#################################### Auto Scaling Group (ASG) ####################################

# This defines the ASG, which will launch instances using the launch configuration defined below
# It also registers the instances with the target group defined below
resource "aws_autoscaling_group" "example" {
  desired_capacity = var.min_instances
  min_size = var.min_instances
  max_size = var.max_instances
  vpc_zone_identifier  = data.aws_subnets.default.ids

  target_group_arns = [aws_lb_target_group.asg.arn]
  health_check_type = "ELB"

  launch_template {
    id      = aws_launch_template.website_server.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "terraform-example-instance"
    propagate_at_launch = true
  }
}

#################################### Launch Configuration ####################################

# This defines the security group for the web server instances
resource "aws_security_group" "instance" {
  name = "terraform-example-instance"

  ingress {
    from_port   = var.server_port
    to_port     = var.server_port
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# This defines the launch configuration to be used by the ASG to launch instances
resource "aws_launch_template" "website_server" {
  name_prefix = "terraform-website-server-"
  image_id        = data.aws_ami.ubuntu.id
  instance_type   = "t2.micro"
  
  vpc_security_group_ids = [aws_security_group.instance.id]

  metadata_options {
    http_endpoint = "enabled"
  }

  user_data = base64encode(<<-EOF
  #!/bin/bash

  echo "Hello, World" > index.html
  nohup busybox httpd -f -p ${var.server_port} &
  # sleep 1800
  # shutdown -h now
  EOF
  )
}

##################################### Target Group ####################################

# The ASG will register instances with this target group
# This accepts traffic from the lb listener rule (defined below) and forwards it to all the instances in the target group
resource "aws_lb_target_group" "asg" {
  name     = "teraform-asg-example"
  port     = var.server_port
  protocol = "HTTP"
  vpc_id   = data.aws_vpc.default.id

  health_check {
    path                = "/"
    protocol            = "HTTP"
    matcher             = "200"
    interval            = 15
    timeout             = 3
    healthy_threshold   = 2
    unhealthy_threshold = 2
  }
}

#################################### Listener Rule ####################################

# This is the 'glue' that connects the ALB to the ASG (Listener (ALB) -> Listener Rule -> Target Group (ASG))

# This listens for traffic on the ALB listener and forwards it to the target group
resource "aws_lb_listener_rule" "asg" {
  listener_arn = aws_lb_listener.http.arn
  priority     = 100

  condition {
    path_pattern {
      values = ["*"]
    }
  }

  action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.asg.arn
  }
}

##################################### Outputs ####################################

output "alb_dns_name" {
  value       = aws_lb.example_alb.dns_name
  description = "the DNS name of the load balancer"
  sensitive   = false
}