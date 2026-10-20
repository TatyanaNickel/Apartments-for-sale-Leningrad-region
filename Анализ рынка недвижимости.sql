/* Проект: анализ данных для агентства недвижимости
 * Цель: 
 * Автор: Никкель Татьяна
 * Дата:12.03.2026
*/


-- Задача 1: Время активности объявлений
-- Определим аномальные значения (выбросы) по значению перцентилей:
-- Найдём id объявлений, которые не содержат выбросы, также оставим пропущенные данные
-- Используем id объявлений (СТЕ filtered_id), которые не содержат выбросы при анализе данных

--ИТОГОВЫЙ запрос
-- Определим аномальные значения (выбросы) по значению перцентилей:	
WITH limits AS (	
	SELECT	
		PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY total_area) AS total_area_limit,	
		PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY rooms) AS rooms_limit,	
		PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY balcony) AS balcony_limit,	
		PERCENTILE_DISC(0.99) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_h,	
		PERCENTILE_DISC(0.01) WITHIN GROUP (ORDER BY ceiling_height) AS ceiling_height_limit_l	
	FROM real_estate.flats	
),	
-- Найдём id объявлений, которые не содержат выбросы:	
filtered_id AS(	
	SELECT id	
	FROM real_estate.flats	
	WHERE	
	total_area < (SELECT total_area_limit FROM limits)	
	AND (rooms < (SELECT rooms_limit FROM limits) OR rooms IS NULL)	
	AND (balcony < (SELECT balcony_limit FROM limits) OR balcony IS NULL)	
	AND ((ceiling_height < (SELECT ceiling_height_limit_h FROM limits)	
	AND ceiling_height > (SELECT ceiling_height_limit_l FROM limits)) OR ceiling_height IS NULL)	
),	
--расчет цены за кв.метр по каждому объявлению
price_square_meter AS(	
	SELECT f.id ,	
		f.total_area ,	
		a.last_price ,	
		a.last_price /f.total_area AS price_sqmeter	
	FROM real_estate.flats f	
	LEFT JOIN real_estate.advertisement a ON a.id =f.id	
	WHERE f.living_area IS NOT NULL OR a.last_price IS NOT NULL	
),	
--распределение на СП и Ленинградскую область (только ГОРОДА)
categorized AS (
    SELECT
        CASE
            WHEN c.city_id = '6X8I' THEN 'Санкт-Петербург'
            ELSE 'Ленинградская область'
        END AS city_category,
        f.id
    FROM real_estate.flats f
    JOIN real_estate.city c ON f.city_id = c.city_id
    JOIN real_estate."type" t  ON f.type_id  = t.type_id 
    WHERE t."type" ='город' --учитываем только ГОРОДА
),
--вся основная агрегация КРОМЕ доли по категориям
aggregated AS (
    SELECT
        c.city_category,
        CASE
            WHEN a.days_exposition <= 7 THEN 'до недели'
            WHEN a.days_exposition <= 30 THEN 'до месяца'
            WHEN a.days_exposition <= 90 THEN 'до трех месяцев'
            WHEN a.days_exposition <= 180 THEN 'до полугода'
            WHEN a.days_exposition > 180 THEN 'более полугода'
            ELSE 'non category'
        END AS group_by_time,
        COUNT(DISTINCT f.id) AS count_flats,
        ROUND(AVG(f.total_area::numeric), 2) AS avg_area,
        PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY f.rooms) AS median_rooms,
        PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY f.floor) AS popular_floor,
        PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY f.balcony) AS balcony_median,
        ROUND(AVG(a.last_price::numeric), 0) AS avg_price,
        ROUND(AVG(p.price_sqmeter::numeric), 0) AS avg_price_sqmeter,
        ROUND(PERCENTILE_DISC(0.5) WITHIN GROUP (ORDER BY p.price_sqmeter::numeric), 0) AS median_price_sqmeter,
        ROUND(MIN(p.price_sqmeter::numeric), 0) AS min_price_sqmeter,
        ROUND(MAX(p.price_sqmeter::numeric), 0) AS max_price_sqmeter
    FROM real_estate.advertisement a
    JOIN real_estate.flats f ON a.id = f.id
    JOIN categorized AS c ON c.id = f.id
    JOIN price_square_meter AS p ON p.id = f.id
    WHERE a.first_day_exposition BETWEEN '2014-12-31'AND '2019-01-01' AND --условие объявление только за полные годы
    f.id IN (SELECT * FROM filtered_id)  --условие id объявлений, которые не содержат выбросы
    GROUP BY c.city_category, group_by_time
),
-- расчет общего количества объявлений в категории для расчета доли через оконную ф-цию
category_totals AS (
    SELECT
        city_category,
        SUM(count_flats) AS total_in_category -- общее количество объявлений в категории
    FROM aggregated
    GROUP BY city_category
)
SELECT
    a.city_category,
    a.group_by_time,
    a.count_flats,
    ct.total_in_category,  -- общее количество объявлений в категории
    ROUND((a.count_flats * 100.0) / ct.total_in_category, 2) AS percentage_in_category,  -- доля группы в категории (%)
    a.avg_area AS "средняя площадь",
    a.median_rooms AS "кол-во комнат",
    a.popular_floor AS "популярный этаж",
    a.balcony_median AS "балкон",
    a.avg_price AS avg_price,
    a.avg_price_sqmeter AS avg_price_sqmeter,
    a.median_price_sqmeter AS mediana_price_sqmeter,
    a.min_price_sqmeter AS min_price_sqmeter,
    a.max_price_sqmeter AS max_price_sqmeter
FROM aggregated a
JOIN category_totals ct ON a.city_category = ct.city_category
ORDER BY a.city_category, a.group_by_time;


-- Задача 2: Сезонность объявлений
--Через определение продолжительности активности объявления по-месячно, проанализировать наличие сезонности активности объявлений

--ИТОГОВЫЙ запрос
set lc_time = 'ru_RU';
--Выводим месяцы выкладки и снятия объявления
WITH cte1 AS(
	SELECT a.id ,
  		TO_CHAR (a.first_day_exposition, 'TMmon') AS month_begin,  
  		TO_CHAR (a.first_day_exposition + a.days_exposition*INTERVAL '1 day', 'TMmon') AS month_end,
  		a.last_price 
	FROM real_estate.advertisement a 
	WHERE a.first_day_exposition>= '2015-01-01' AND a.first_day_exposition< '2019-01-01'
)
--Соединяем данные с месяцами выкладки и снятия объявления
SELECT 'month_begin' AS segment,
	a1.month_begin AS month,
	COUNT(a1.id ),
	ROUND( AVG(f.total_area::numeric ), 2) AS avg_total_area,
	ROUND( SUM(a1.last_price::numeric) /SUM(f.total_area::numeric ),2) AS avg_sqmeter
FROM real_estate.flats f 
JOIN cte1 AS a1 ON a1.id =f.id 
LEFT JOIN real_estate."type" t ON f.type_id = t.type_id 
WHERE t."type"  = 'город'
GROUP BY a1.month_begin
UNION ALL
SELECT 'month_end' AS segment,
	a1.month_end AS month,
	COUNT(a1.id ),
	ROUND(AVG(f.total_area::numeric ), 2) AS avg_total_area,
	ROUND(SUM(a1.last_price::numeric) /SUM(f.total_area::numeric ),2) AS avg_sqmeter
FROM real_estate.flats f 
JOIN cte1 AS a1 ON a1.id =f.id 
LEFT JOIN real_estate."type" t ON f.type_id = t.type_id 
WHERE t."type"  = 'город' AND a1.month_end  IS NOT NULL
GROUP BY a1.month_end 
ORDER BY segment, "month" ;
