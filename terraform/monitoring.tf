locals {
  # Monitoring dashboards use folder-scoped selectors. Monium alerts need
  # project/cluster and the reserved Yandex service identifiers instead.
  deployment = "deployment=\"${var.prefix}\""
  alb_scope  = local.enabled ? "load_balancer=\"${yandex_alb_load_balancer.public[0].id}|${yandex_alb_load_balancer.public[0].name}\", zone=\"-\"" : ""
  db_scope   = local.enabled ? "resource_id=\"${yandex_mdb_postgresql_cluster.db[0].id}\"" : ""
  fn_scope   = local.enabled ? "resource_id=\"${yandex_function.writer[0].id}\"" : ""
  vm_scope   = "resource_id=\"${var.prefix}-vm-*\", resource_type=\"vm\""

  rps = "series_sum({service=\"application-load-balancer\", name=\"load_balancer.requests_count_per_second\", ${local.alb_scope}, code=\"*\"})"
  queries = {
    up          = "{service=\"custom\", name=\"taskflow.up\", ${local.deployment}}"
    healthy     = "{service=\"custom\", name=\"taskflow.healthy\", ${local.deployment}}"
    requests    = "integral(${local.rps})"
    rate        = local.rps
    errors      = "series_sum({service=\"application-load-balancer\", name=\"load_balancer.requests_count_per_second\", ${local.alb_scope}, code=\"5*\"})"
    latency     = "histogram_percentile(95, \"bin\", series_sum(\"bin\", {service=\"application-load-balancer\", name=\"load_balancer.requests_latency_milliseconds\", ${local.alb_scope}, bin=\"*\"}))"
    probe       = "{service=\"custom\", name=\"taskflow.probe_ms\", ${local.deployment}}"
    queue       = "{service=\"message-queue\", name=\"queue.messages.stored_count\"}"
    function    = "series_sum({service=\"serverless-functions\", name=\"functions_errors\", ${local.fn_scope}})"
    calls       = "series_sum({service=\"serverless-functions\", name=\"functions_finished\", ${local.fn_scope}})"
    db          = "series_min({service=\"managed-postgresql\", name=\"postgres-is_alive\", ${local.db_scope}})"
    connections = "{service=\"managed-postgresql\", name=\"postgres_total_connections\", ${local.db_scope}}"
    cpu         = "{service=\"compute\", name=\"cpu_usage\", ${local.vm_scope}}"
    memory      = "{service=\"custom\", name=\"taskflow.ram_percent\", ${local.deployment}}"
    disk        = "{service=\"custom\", name=\"taskflow.disk_percent\", ${local.deployment}}"
    inflight    = "{service=\"message-queue\", name=\"queue.messages.inflight_count\"}"
  }

  panels = [
    ["up", "Доступность /health · 1 = OK"],
    ["healthy", "Доступные бэкенды · из двух"],
    ["rate", "HTTP · запросов/с"],
    ["requests", "Запросы с начала интервала · оценка"],
    ["errors", "HTTP 5xx · ошибок/с"],
    ["latency", "Задержка ALB · p95, мс"],
    ["probe", "Проверка /health · мс"],
    ["db", "PostgreSQL · 1 = доступен"],
    ["connections", "PostgreSQL · подключения"],
    ["cpu", "Загрузка CPU ВМ · %"],
    ["memory", "Использование памяти ВМ · %"],
    ["disk", "Занято на корневом диске ВМ · %"],
    ["queue", "Сообщения в очередях каталога · шт."],
    ["inflight", "Сообщения в обработке · шт."],
    ["calls", "Завершённые вызовы записи истории"],
    ["function", "Ошибки функции записи истории"]
  ]

  monium_queries = {
    for k, q in local.queries : k => replace(
      replace(q, "/service=\"([a-z-]+)\"/", "project=\"folder__${var.folder_id}\", cluster=\"default\", service=\"__$${1}__\""),
      "__custom__", "custom"
    )
  }
  alerts = {
    errors   = { aggregation = "max", comparison = ">", threshold = 0.05, window = "3m", missing = "OK" }
    latency  = { aggregation = "avg", comparison = ">", threshold = 1000, window = "5m", missing = "OK" }
    healthy  = { aggregation = "max", comparison = "<", threshold = 1, window = "3m", missing = "No data" }
    function = { aggregation = "max", comparison = ">", threshold = 0, window = "5m", missing = "OK" }
    queue    = { aggregation = "min", comparison = ">", threshold = 20, window = "5m", missing = "No data" }
    up       = { aggregation = "max", comparison = "<", threshold = 1, window = "3m", missing = "No data" }
    db       = { aggregation = "max", comparison = "<", threshold = 1, window = "3m", missing = "No data" }
  }
}

resource "yandex_monitoring_dashboard" "main" {
  count     = local.instances
  folder_id = var.folder_id
  name      = "${var.prefix}-dashboard"
  title     = "${var.prefix} · приложение и инфраструктура"

  dynamic "widgets" {
    for_each = local.panels
    content {
      chart {
        title          = widgets.value[1]
        chart_id       = widgets.value[0]
        display_legend = true
        queries {
          target {
            text_mode = true
            query     = local.queries[widgets.value[0]]
          }
        }
      }
      position {
        x = (widgets.key % 2) * 12
        y = floor(widgets.key / 2) * 6
        w = 12
        h = 6
      }
    }
  }
}

output "dashboard_id" {
  value = one(yandex_monitoring_dashboard.main[*].id)
}

output "monium_alerts" {
  description = "Manual Monium setup. Apply these settings to both missing-data policies."
  value = local.enabled ? {
    for k, spec in local.alerts : k => merge(spec, {
      name  = "${var.prefix}-${k}"
      query = k == "queue" ? "series_max(${local.monium_queries[k]})" : local.monium_queries[k]
    })
  } : null
}

output "monium_queries" {
  value = local.enabled ? local.monium_queries : null
}
