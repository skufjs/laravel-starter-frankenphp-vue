# ==============================================================================
# Многоэтапный образ FrankenPHP, PHP 8.5 Debian (Laravel API)
# ==============================================================================
# Context: папка api/
# Stages:
#   php-base     — общая база: PHP, расширения, Composer
#   development  — dev-среда: Xdebug, код монтируется с хоста
#   production   — prod-образ: код и рабочие зависимости внутри
# ==============================================================================

FROM dunglas/frankenphp:1.14.3-php8.5.14-trixie AS php-base

# Расширения PHP: install-php-extensions уже есть в образе FrankenPHP
RUN set -eux; \
    apt-get update; \
    apt-get install -y --no-install-recommends curl git unzip; \
    rm -rf /var/lib/apt/lists/*; \
    install-php-extensions pdo_pgsql pgsql gd bcmath zip intl sockets pcntl redis

COPY --from=composer:2.11.4 /usr/bin/composer /usr/bin/composer

# Рабочие папки FrankenPHP: процесс работает не от root
RUN chown -R www-data:www-data /config /data

# Проверка из образа годится только для сервера, а здесь работают и очередь,
# и планировщик. Своя проверка сервера — в compose-файлах
HEALTHCHECK NONE

WORKDIR /var/www/laravel
RUN chown www-data:www-data /var/www/laravel

STOPSIGNAL SIGTERM
EXPOSE 8000

# ==============================================================================
# Development образ: код и vendor приходят с хоста
# ==============================================================================
FROM php-base AS development

# Xdebug включается через XDEBUG_MODE в api/.env
RUN install-php-extensions xdebug

COPY docker/php/php.ini /usr/local/etc/php/conf.d/local.ini

USER www-data

CMD ["php", "artisan", "octane:start", "--server=frankenphp", "--host=0.0.0.0", "--port=8000"]

# ==============================================================================
# Production образ: код и рабочие зависимости внутри
# ==============================================================================
FROM php-base AS production

COPY docker/php/php.prod.ini /usr/local/etc/php/conf.d/local.ini

# Зависимости отдельным слоем: он не пересобирается при правках кода
COPY composer.json composer.lock ./
RUN composer install --no-dev --no-interaction --no-scripts --no-autoloader --no-progress

COPY . ./

# Код принадлежит root, писать приложение может только в storage и bootstrap/cache
RUN set -eux; \
    mkdir -p \
      bootstrap/cache \
      storage/app/private storage/app/public storage/logs \
      storage/framework/cache/data storage/framework/sessions storage/framework/views; \
    composer dump-autoload --no-dev --classmap-authoritative --no-scripts; \
    php artisan package:discover --ansi; \
    ln -s /var/www/laravel/storage/app/public public/storage; \
    chown -R www-data:www-data storage bootstrap/cache

USER www-data

CMD ["php", "artisan", "octane:start", "--server=frankenphp", "--host=0.0.0.0", "--port=8000"]
