FROM composer:2 AS oidc
WORKDIR /opt/oidc
RUN composer require --no-interaction firebase/php-jwt:^7

FROM php:8.4-apache
RUN docker-php-ext-install pdo_mysql
COPY --from=oidc /opt/oidc/vendor /opt/oidc/vendor
