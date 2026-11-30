data "aws_ssm_parameter" "windows_2022" {
  name = "/aws/service/ami-windows-latest/Windows_Server-2022-English-Full-Base"
}

resource "aws_security_group" "werkplek_it" {
  name        = "hr-werkplek-it-sg"
  description = "Private IT-testwerkplek"
  vpc_id      = aws_vpc.hr.id
}

resource "aws_instance" "werkplek_it" {
  ami                         = data.aws_ssm_parameter.windows_2022.value
  instance_type               = "t3.medium"
  iam_instance_profile        = aws_iam_instance_profile.werkplek_ssm.name
  subnet_id                   = aws_subnet.werkplekken.id
  vpc_security_group_ids      = [aws_security_group.werkplek_it.id]
  associate_public_ip_address = false

  root_block_device {
    volume_type = "gp3"
    volume_size = 40
    encrypted   = true
  }

  metadata_options {
    http_tokens = "required"
  }

  lifecycle {
    ignore_changes = [ami]
  }

  tags = {
    Name    = "hr-werkplek-it-test"
    Functie = "IT"
  }
}