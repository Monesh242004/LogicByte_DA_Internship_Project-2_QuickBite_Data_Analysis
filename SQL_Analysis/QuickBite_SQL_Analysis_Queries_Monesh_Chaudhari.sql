-- QuickBite Project 2 | PostgreSQL analysis queries
-- Run after QuickBite_SQL_Schema_Load_Mohit_Chaudhari.sql.

-- 1) Cancellation rate by restaurant city and cancellation reason.
SELECT r.city AS restaurant_city,
       o.cancel_reason,
       COUNT(*) AS cancelled_orders
FROM orders_clean o
JOIN restaurants r ON r.restaurant_id = o.restaurant_id
WHERE o.status = 'Cancelled'
GROUP BY r.city, o.cancel_reason
ORDER BY r.city, cancelled_orders DESC;

-- 2) Overall cancellation rate by restaurant city (all orders form the denominator).
SELECT r.city AS restaurant_city,
       COUNT(*) AS total_orders,
       COUNT(*) FILTER (WHERE o.status = 'Cancelled') AS cancelled_orders,
       COUNT(*) FILTER (WHERE o.status = 'Cancelled')::numeric
           / NULLIF(COUNT(*), 0) AS cancellation_rate
FROM orders_clean o
JOIN restaurants r ON r.restaurant_id = o.restaurant_id
GROUP BY r.city
ORDER BY cancellation_rate DESC;

-- 3) Average delivery time and late rate by restaurant city.
SELECT r.city AS restaurant_city,
       COUNT(*) FILTER (WHERE o.delivery_minutes IS NOT NULL) AS measurable_deliveries,
       AVG(o.delivery_minutes) AS avg_delivery_minutes,
       AVG(o.is_late::numeric) FILTER (WHERE o.is_late IS NOT NULL) AS late_rate
FROM orders_clean o
JOIN restaurants r ON r.restaurant_id = o.restaurant_id
WHERE o.status = 'Delivered'
GROUP BY r.city
ORDER BY late_rate DESC;

-- 4) Late rate by rider vehicle type. LEFT JOIN retains any unassigned orders;
-- NULL vehicle rows are excluded from the measurable-delivery denominator.
SELECT rd.vehicle_type,
       COUNT(*) AS measurable_deliveries,
       SUM(o.is_late) AS late_orders,
       AVG(o.is_late::numeric) AS late_rate,
       AVG(o.delivery_minutes) AS avg_delivery_minutes
FROM orders_clean o
LEFT JOIN riders rd ON rd.rider_id = o.rider_id
WHERE o.status = 'Delivered'
  AND o.delivery_minutes IS NOT NULL
  AND o.is_late IS NOT NULL
GROUP BY rd.vehicle_type
ORDER BY late_rate DESC;

-- 5) Late percentage by restaurant city x order hour.
SELECT r.city AS restaurant_city,
       o.order_hour,
       COUNT(*) AS measurable_deliveries,
       AVG(o.is_late::numeric) AS late_rate
FROM orders_clean o
JOIN restaurants r ON r.restaurant_id = o.restaurant_id
WHERE o.status = 'Delivered'
  AND o.delivery_minutes IS NOT NULL
  AND o.is_late IS NOT NULL
GROUP BY r.city, o.order_hour
ORDER BY r.city, o.order_hour;

-- 6) Restaurant performance.
SELECT r.restaurant_id,
       r.restaurant_name,
       r.city AS restaurant_city,
       COUNT(*) FILTER (WHERE o.status = 'Delivered') AS delivered_orders,
       AVG(o.delivery_minutes) AS avg_delivery_minutes,
       AVG(o.is_late::numeric) FILTER (WHERE o.is_late IS NOT NULL) AS late_rate,
       AVG(o.rating) FILTER (WHERE o.rating IS NOT NULL) AS avg_rating,
       SUM(o.net_revenue) AS net_revenue
FROM restaurants r
LEFT JOIN orders_clean o ON o.restaurant_id = r.restaurant_id
GROUP BY r.restaurant_id, r.restaurant_name, r.city
ORDER BY delivered_orders DESC, late_rate DESC;

-- 7) Repeat-order rate after a customer's first Delivered order, split by first-order lateness.
-- Repeat = at least one later Delivered order during the available observation period.
WITH delivered AS (
    SELECT customer_id, order_id, order_time, is_late,
           ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY order_time, order_id) AS rn
    FROM orders_clean
    WHERE status = 'Delivered'
), first_order AS (
    SELECT customer_id, order_id, order_time, is_late
    FROM delivered WHERE rn = 1
), repeats AS (
    SELECT DISTINCT f.customer_id
    FROM first_order f
    JOIN delivered d ON d.customer_id = f.customer_id
                    AND (d.order_time, d.order_id) > (f.order_time, f.order_id)
)
SELECT CASE WHEN f.is_late = 1 THEN 'Late'
            WHEN f.is_late = 0 THEN 'On time'
       END AS first_order_lateness,
       COUNT(*) AS customers,
       COUNT(r.customer_id) AS repeat_customers,
       COUNT(r.customer_id)::numeric / NULLIF(COUNT(*), 0) AS repeat_rate
FROM first_order f
LEFT JOIN repeats r ON r.customer_id = f.customer_id
WHERE f.is_late IS NOT NULL
GROUP BY first_order_lateness
ORDER BY first_order_lateness;

-- 8) Repeat-order rate for QUICK50 vs no QUICK50 on the first Delivered order.
WITH delivered AS (
    SELECT customer_id, order_id, order_time, coupon_code,
           ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY order_time, order_id) AS rn
    FROM orders_clean
    WHERE status = 'Delivered'
), first_order AS (
    SELECT customer_id, order_id, order_time, coupon_code
    FROM delivered WHERE rn = 1
), repeats AS (
    SELECT DISTINCT f.customer_id
    FROM first_order f
    JOIN delivered d ON d.customer_id = f.customer_id
                    AND (d.order_time, d.order_id) > (f.order_time, f.order_id)
)
SELECT CASE WHEN f.coupon_code = 'QUICK50' THEN 'QUICK50 on first delivered order'
            ELSE 'No QUICK50 on first delivered order'
       END AS first_coupon_group,
       COUNT(*) AS customers,
       COUNT(r.customer_id) AS repeat_customers,
       COUNT(r.customer_id)::numeric / NULLIF(COUNT(*), 0) AS repeat_rate
FROM first_order f
LEFT JOIN repeats r ON r.customer_id = f.customer_id
GROUP BY first_coupon_group
ORDER BY first_coupon_group;

-- 9) Customer cohort retention. Cohort = month of first Delivered order.
-- Months beyond the last order month are left NULL (not converted to 0%).
WITH delivered AS (
    SELECT customer_id, order_time,
           DATE_TRUNC('month', order_time)::date AS activity_month,
           ROW_NUMBER() OVER (PARTITION BY customer_id ORDER BY order_time, order_id) AS rn
    FROM orders_clean
    WHERE status = 'Delivered'
), first_delivered AS (
    SELECT customer_id, activity_month AS cohort_month
    FROM delivered WHERE rn = 1
), activity AS (
    SELECT DISTINCT customer_id, activity_month FROM delivered
), cohort_size AS (
    SELECT cohort_month, COUNT(DISTINCT customer_id) AS cohort_customers
    FROM first_delivered GROUP BY cohort_month
), last_month AS (
    SELECT MAX(DATE_TRUNC('month', order_time)::date) AS max_month FROM orders_clean
), overall_age AS (
    SELECT ((EXTRACT(YEAR FROM MAX(max_month))::int - EXTRACT(YEAR FROM MIN(cohort_month))::int) * 12
            + EXTRACT(MONTH FROM MAX(max_month))::int - EXTRACT(MONTH FROM MIN(cohort_month))::int) AS max_age
    FROM last_month CROSS JOIN cohort_size
), cohort_ages AS (
    SELECT c.cohort_month, c.cohort_customers, gs.age_month,
           (c.cohort_month + (gs.age_month || ' month')::interval)::date AS activity_month,
           lm.max_month
    FROM cohort_size c
    CROSS JOIN overall_age oa
    CROSS JOIN last_month lm
    CROSS JOIN LATERAL GENERATE_SERIES(0, oa.max_age) AS gs(age_month)
), retained AS (
    SELECT ca.cohort_month, ca.cohort_customers, ca.age_month,
           ca.activity_month, ca.max_month,
           COUNT(DISTINCT a.customer_id) AS active_customers
    FROM cohort_ages ca
    LEFT JOIN first_delivered fd ON fd.cohort_month = ca.cohort_month
    LEFT JOIN activity a ON a.customer_id = fd.customer_id
                        AND a.activity_month = ca.activity_month
    GROUP BY ca.cohort_month, ca.cohort_customers, ca.age_month, ca.activity_month, ca.max_month
)
SELECT cohort_month,
       cohort_customers,
       age_month,
       CASE WHEN activity_month > max_month THEN NULL ELSE active_customers END AS active_customers,
       CASE WHEN activity_month > max_month THEN NULL
            ELSE active_customers::numeric / NULLIF(cohort_customers, 0) END AS retention_rate
FROM retained
ORDER BY cohort_month, age_month;

-- 10) Promised vs actual delivery time by promised time bucket.
SELECT promised_minutes,
       COUNT(*) AS measurable_deliveries,
       AVG(promised_minutes) AS avg_promised_minutes,
       AVG(delivery_minutes) AS avg_actual_minutes,
       PERCENTILE_CONT(0.5) WITHIN GROUP (ORDER BY delivery_minutes) AS median_actual_minutes,
       AVG(is_late::numeric) AS late_rate
FROM orders_clean
WHERE status = 'Delivered'
  AND delivery_minutes IS NOT NULL
GROUP BY promised_minutes
ORDER BY promised_minutes;

-- 11) Average customer rating by delay band (ratings with NULL are excluded).
WITH scored AS (
    SELECT rating,
           CASE WHEN delivery_minutes <= promised_minutes THEN 'On time / early'
                WHEN delivery_minutes - promised_minutes <= 10 THEN '1-10 min late'
                ELSE '>10 min late' END AS delay_band
    FROM orders_clean
    WHERE status = 'Delivered'
      AND delivery_minutes IS NOT NULL
      AND rating IS NOT NULL
)
SELECT delay_band, COUNT(*) AS rated_orders, AVG(rating) AS avg_rating
FROM scored
GROUP BY delay_band
ORDER BY CASE delay_band WHEN 'On time / early' THEN 1 WHEN '1-10 min late' THEN 2 ELSE 3 END;

-- 12) Coupon usage and delivery performance.
SELECT COALESCE(coupon_code, 'No coupon') AS coupon_group,
       COUNT(*) AS total_orders,
       COUNT(*) FILTER (WHERE status='Delivered') AS delivered_orders,
       COUNT(*) FILTER (WHERE status='Cancelled') AS cancelled_orders,
       SUM(net_revenue) AS net_revenue,
       AVG(rating) FILTER (WHERE rating IS NOT NULL) AS avg_rating
FROM orders_clean
GROUP BY coupon_group
ORDER BY total_orders DESC;

-- 13) Join row-count check: LEFT JOIN must preserve every order row.
SELECT (SELECT COUNT(*) FROM orders_clean) AS orders_before_join,
       (SELECT COUNT(*)
        FROM orders_clean o
        LEFT JOIN customers c ON c.customer_id=o.customer_id
        LEFT JOIN restaurants r ON r.restaurant_id=o.restaurant_id
        LEFT JOIN riders rd ON rd.rider_id=o.rider_id) AS rows_after_left_joins;

-- 14) Null rider assignment audit; do not drop these records from order-level analysis.
SELECT status, cancel_reason, COUNT(*) AS rows
FROM orders_clean
WHERE rider_id IS NULL
GROUP BY status, cancel_reason
ORDER BY rows DESC;
