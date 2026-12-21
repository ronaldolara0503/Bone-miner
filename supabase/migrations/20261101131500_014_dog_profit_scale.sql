/*
# 014 — Nueva escala de ganancia de los perros (decisión de Ronaldo, 2026-11-01)

Antes todos los perros daban el mismo +12% en 7 días. Nueva escala,
respectivamente desde el perro nº 1: 7%, 8%, 9%, 10% y 11% de ganancia
en 7 días sobre el precio.

La producción diaria es entera, así que se redondea al entero más
cercano y la ganancia real queda a ±0,1 puntos del objetivo:

| Perro       | Precio | Objetivo | per_day | Total 7 días | Ganancia real | cap  |
|-------------|--------|----------|---------|--------------|---------------|------|
| Cachorro    | 1.000  | +7%      | 153     | 1.071        | +7,10%        | 107  |
| Sabueso     | 3.000  | +8%      | 463     | 3.241        | +8,03%        | 324  |
| Pastor      | 10.000 | +9%      | 1.557   | 10.899       | +8,99%        | 1.090|
| Husky       | 25.000 | +10%     | 3.929   | 27.503       | +10,01%       | 2.750|
| León Dorado | 75.000 | +11%     | 11.893  | 83.251       | +11,00%       | 8.325|

El tope de reclamo (cap) se mantiene como 0,7 días de producción.

Nota: claim_dog lee per_day y cap de dog_types en el momento del
reclamo, por lo que la nueva escala se aplica también a los perros
ya comprados y activos cuando se aplique esta migración.
*/

UPDATE dog_types SET per_day = 153,   cap = 107  WHERE id = 1;
UPDATE dog_types SET per_day = 463,   cap = 324  WHERE id = 2;
UPDATE dog_types SET per_day = 1557,  cap = 1090 WHERE id = 3;
UPDATE dog_types SET per_day = 3929,  cap = 2750 WHERE id = 4;
UPDATE dog_types SET per_day = 11893, cap = 8325 WHERE id = 5;
