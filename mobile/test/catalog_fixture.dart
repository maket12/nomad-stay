const studioId = '10000000-0000-4000-8000-000000000001';

const studioPricing = {
  'price_per_night': 58,
  'taxes_and_fees_total': 45,
  'final_total_price': 625,
  'payable_now': 615,
  'payable_at_property': 10,
  'refundable_deposit': 50,
};

const studio = {
  'property_id': studioId,
  'title': 'Saigon Work Studio',
  'city': 'Ho Chi Minh City',
  'property_type': 'apartment',
  'is_demo': true,
  'nomad_metrics': {
    'wifi_download_mbps': 115,
    'last_verified_at': '2026-12-10T08:00:00Z',
    'wifi_source': 'Демонстрационный замер',
    'has_verified_workspace': true,
  },
};

const studioSearch = {
  'meta': {'total_found': 1, 'nights': 10, 'currency': 'USD'},
  'items': [
    {...studio, 'room_id': 'room-1', 'pricing': studioPricing},
  ],
};

const studioDetails = {
  ...studio,
  'description': 'Студия с рабочим столом и отдельной кухней',
  'rooms': [
    {
      'room_id': 'room-1',
      'name': 'Студия',
      'capacity': 2,
      'pricing': studioPricing,
    },
  ],
};
