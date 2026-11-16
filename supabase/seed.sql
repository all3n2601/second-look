-- DEMO data only: dorm move-out listings around Northeastern (42.3398, -71.0892).
-- All rows are fake, is_demo = true, device_id 'demo-seed'. Re-runnable.
delete from public.listings where is_demo = true and device_id = 'demo-seed';

insert into public.listings (device_id, title, category_id, lat, lng, is_demo, created_at) values
  ('demo-seed', 'Mini fridge, works great', 'small_appliance', 42.3402, -71.0885, true, now() - interval '2 hours'),
  ('demo-seed', 'Desk lamp with LED bulb', 'bulb_led', 42.3391, -71.0901, true, now() - interval '5 hours'),
  ('demo-seed', 'Bag of USB-C and lightning cables', 'ewaste_charger_cable', 42.3385, -71.0872, true, now() - interval '1 hours'),
  ('demo-seed', 'Winter coat, size M', 'textile', 42.341, -71.0921, true, now() - interval '8 hours'),
  ('demo-seed', 'Microwave, 700W', 'small_appliance', 42.3376, -71.0868, true, now() - interval '12 hours'),
  ('demo-seed', 'Box of phone chargers', 'ewaste_charger_cable', 42.342, -71.0899, true, now() - interval '3 hours'),
  ('demo-seed', 'Bedding set, twin XL, washed', 'textile', 42.3365, -71.0933, true, now() - interval '20 hours'),
  ('demo-seed', 'Electric kettle', 'small_appliance', 42.3398, -71.0845, true, now() - interval '6 hours'),
  ('demo-seed', 'Unopened pack of AA batteries', 'battery_alkaline', 42.3414, -71.0874, true, now() - interval '4 hours'),
  ('demo-seed', 'Wired earbuds and aux cables', 'ewaste_charger_cable', 42.343, -71.091, true, now() - interval '9 hours'),
  ('demo-seed', 'Hoodies, various sizes', 'textile', 42.3358, -71.089, true, now() - interval '15 hours'),
  ('demo-seed', 'Small desk fan', 'small_appliance', 42.3407, -71.0952, true, now() - interval '7 hours'),
  ('demo-seed', 'Sealed pasta and canned beans', 'food_packaged', 42.3381, -71.0915, true, now() - interval '2 hours'),
  ('demo-seed', 'Rice cooker', 'small_appliance', 42.3372, -71.0842, true, now() - interval '18 hours'),
  ('demo-seed', 'Old keyboard and mouse', 'ewaste_small', 42.3395, -71.0941, true, now() - interval '10 hours'),
  ('demo-seed', 'Curtains, blackout', 'textile', 42.3425, -71.0861, true, now() - interval '25 hours'),
  ('demo-seed', 'Power strips and extension cord', 'ewaste_charger_cable', 42.3388, -71.0828, true, now() - interval '11 hours'),
  ('demo-seed', 'Toaster oven', 'small_appliance', 42.3446, -71.0888, true, now() - interval '30 hours'),
  ('demo-seed', 'Spare LED bulbs, 6 pack', 'bulb_led', 42.335, -71.0865, true, now() - interval '14 hours'),
  ('demo-seed', 'Jeans and sweaters bag', 'textile', 42.3436, -71.0935, true, now() - interval '22 hours'),
  ('demo-seed', 'Portable speaker, no charger', 'ewaste_small', 42.3412, -71.0829, true, now() - interval '16 hours'),
  ('demo-seed', 'Coffee maker', 'small_appliance', 42.3369, -71.0905, true, now() - interval '27 hours'),
  ('demo-seed', 'Laptop charger, 65W', 'ewaste_charger_cable', 42.3403, -71.0858, true, now() - interval '13 hours'),
  ('demo-seed', 'Unopened snack bars and tea', 'food_packaged', 42.3392, -71.087, true, now() - interval '1 hours'),
  ('demo-seed', 'Bath towels, set of 4', 'textile', 42.3379, -71.0947, true, now() - interval '35 hours');
