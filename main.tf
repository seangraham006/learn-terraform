# REMEMBER: Run `terraform destroy` when done to avoid charges!

provider "aws" {
  region = "us-west-2"
}

data "aws_ami" "ubuntu" {
  most_recent = true

  filter {
    name   = "name"
    values = ["ubuntu/images/hvm-ssd-gp3/ubuntu-noble-24.04-amd64-server-*"]
  }

  owners = ["099720109477"] # Canonical
}

resource "aws_instance" "app_server" {
  ami           = data.aws_ami.ubuntu.id
  instance_type = "t2.micro"

  tags = {
    Name = "learn-terraform-now"
  }

  metadata_options {
    http_endpoint = "enabled"
  }

  user_data = <<-EOF
    #!/bin/bash
    shutdown -h +60
  EOF

  root_block_device {
    delete_on_termination = true
  }
}

output "public_ip" {
  value = aws_instance.app_server.public_ip
}
