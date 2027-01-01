output "api_endpoint" {
  description = "Base URL of the API. Build the pages with it (PASSAROUND_API)."
  value       = aws_apigatewayv2_api.this.api_endpoint
}

output "lambda_function_name" {
  value = aws_lambda_function.this.function_name
}
