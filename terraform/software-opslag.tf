resource "aws_s3_bucket" "werkplek_software" {
  bucket_prefix = "hr-werkplek-software-"
}

resource "aws_s3_bucket_public_access_block" "werkplek_software" {
  bucket = aws_s3_bucket.werkplek_software.id

  block_public_acls       = true
  ignore_public_acls      = true
  block_public_policy     = true
  restrict_public_buckets = true
}

output "software_bucket" {
  value = aws_s3_bucket.werkplek_software.bucket
}