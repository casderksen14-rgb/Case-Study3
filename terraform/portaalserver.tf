data "aws_ssm_parameter" "ubuntu_2404" {
  name = "/aws/service/canonical/ubuntu/server/24.04/stable/current/amd64/hvm/ebs-gp3/ami-id"
}

resource "aws_key_pair" "portaal" {
  key_name   = "hr-portaal-key"
  public_key = file(pathexpand("~/.ssh/hr-portaal.pub"))
}

resource "aws_instance" "portaal" {
  ami                         = data.aws_ssm_parameter.ubuntu_2404.value
  instance_type               = "t3.medium"
  subnet_id                   = aws_subnet.portaal.id
  vpc_security_group_ids      = [aws_security_group.portaal.id]
  key_name                    = aws_key_pair.portaal.key_name
  associate_public_ip_address = true
  iam_instance_profile        = aws_iam_instance_profile.portaal_onboarding.name

  root_block_device {
    volume_type = "gp3"
    volume_size = 30
    encrypted   = true
  }

  metadata_options {
    http_tokens = "required"
  }

  lifecycle {
    ignore_changes = [ami]
  }

  tags = {
    Name = "hr-portaal-server"
  }
}

output "portaal_ip" {
  description = "Public IPv4-adres voor de SSH-verbinding"
  value       = aws_instance.portaal.public_ip
}
