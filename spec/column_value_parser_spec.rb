require 'spec_helper'

describe Trino::Client::ColumnValueParser do
  def column_value(data, type, scalar_parser = nil)
    column = Struct.new(:type, :name).new(type)
    Trino::Client::ColumnValueParser.new(column, scalar_parser).value(data)
  end

  it 'parses varchar values' do
    data = 'a string'
    type = 'varchar'
    expected_value = 'a string'
    expect(column_value(data, type)).to eq(expected_value)
  end

  it 'converts scalar values if configured to do so' do
    data = '2022-07-01T14:53:02Z'
    type = 'timestamp with time zone'
    scalar_parser = ->(value, _dtype) { Time.parse(value) }
    expected_value = Time.parse(data)
    expect(column_value(data, type, scalar_parser)).to eq(expected_value)
  end

  it 'parses array type values' do
    data = [1, 2, 3, 4]
    type = 'array(integer, integer, integer, integer)'
    expected_value = [1, 2, 3, 4]
    expect(column_value(data, type)).to eq(expected_value)
  end

  it 'parses row type values' do
    data = [
      'userId',
      'userLogin',
      'SKU_FREE',
      'TYPE_USER',
      '2022-07-01T14:53:02Z',
      ''
    ]
    type = 'row(id varchar, "name" varchar, plan_sku varchar, type varchar, created_at timestamp with time zone, organization_tenant_name varchar)'
    expected_value = {
      'id' => 'userId',
      'name' => 'userLogin',
      'plan_sku' => 'SKU_FREE',
      'type' => 'TYPE_USER',
      'created_at' => '2022-07-01T14:53:02Z',
      'organization_tenant_name' => ''
    }
    expect(column_value(data, type)).to eq(expected_value)
  end

  it 'parses an array of row type values' do
    data = [[
      'userId',
      'userLogin',
      'SKU_FREE',
      'TYPE_USER',
      '2022-07-01T14:53:02Z',
      ''
    ]]
    type = 'array(row(id varchar, "name" varchar, plan_sku varchar, type varchar, created_at timestamp with time zone, organization_tenant_name varchar))'
    expected_value = [{
      'id' => 'userId',
      'name' => 'userLogin',
      'plan_sku' => 'SKU_FREE',
      'type' => 'TYPE_USER',
      'created_at' => '2022-07-01T14:53:02Z',
      'organization_tenant_name' => ''
    }]
    expect(column_value(data, type)).to eq(expected_value)
  end

  it 'parses row type values that have an array in them' do
    data = [
      'userId',
      %w[userLogin1 userLogin2],
      'value'
    ]
    type = 'row(id varchar, logins array(varchar), onemore varchar)'
    expected_value = {
      'id' => 'userId',
      'logins' => %w[userLogin1 userLogin2],
      'onemore' => 'value'
    }
    expect(column_value(data, type)).to eq(expected_value)
  end

  it 'parses row type values that have a row in them' do
    data = [
      'userId',
      ['userLogin', '2022-07-01T14:53:02Z', 1234],
      'value'
    ]
    type = 'row(id varchar, subobj row(login varchar, created_at timestamp with time zone, id integer), onemore varchar)'
    expected_value = {
      'id' => 'userId',
      'subobj' => {
        'login' => 'userLogin',
        'created_at' => '2022-07-01T14:53:02Z',
        'id' => 1234
      },
      'onemore' => 'value'
    }
    expect(column_value(data, type)).to eq(expected_value)
  end

  it 'parses row type values that have nested rows in them' do
    data = [
      'userId',
      ['userLogin', '2022-07-01T14:53:02Z', [1234]],
      'value'
    ]
    type = 'row(id varchar, subobj row(login varchar, created_at timestamp with time zone, id row(subid integer)), onemore varchar)'
    expected_value = {
      'id' => 'userId',
      'subobj' => {
        'login' => 'userLogin',
        'created_at' => '2022-07-01T14:53:02Z',
        'id' => {'subid' => 1234}
      },
      'onemore' => 'value'
    }
    expect(column_value(data, type)).to eq(expected_value)
  end

  it 'parses row type values that have types with spaces or commas in them' do
    data = ['2 00:00:00.000', '1-0', '1.50', {'k' => [1, 2]}, 'value']
    type = 'row(i interval day to second, y interval year to month, d decimal(10, 2), m map(varchar, row(p integer, q integer)), onemore varchar)'
    expected_value = {
      'i' => '2 00:00:00.000',
      'y' => '1-0',
      'd' => '1.50',
      'm' => {'k' => [1, 2]},
      'onemore' => 'value'
    }
    expect(column_value(data, type)).to eq(expected_value)
  end

  it 'parses row type values that have quoted field names' do
    data = [1, 2, 3, 4, [5]]
    type = 'row("a b" integer, "c,d" integer, "e(f" integer, "g""h" integer, "i)" row("at with time zone" integer))'
    expected_value = {
      'a b' => 1,
      'c,d' => 2,
      'e(f' => 3,
      'g"h' => 4,
      'i)' => {'at with time zone' => 5}
    }
    expect(column_value(data, type)).to eq(expected_value)
  end

  it 'leaves out row fields without a name' do
    data = [1, '2.50', '2 00:00:00.000', '1-0', '2022-07-01T14:53:02Z', 'value']
    type = 'row(id integer, decimal(10, 2), interval day to second, INTERVAL YEAR TO MONTH, timestamp with time zone, onemore varchar)'
    expect(column_value(data, type)).to eq({'id' => 1, 'onemore' => 'value'})
  end

  it 'passes the type of each row field to the scalar parser' do
    data = ['{"a": 1}', '1.50', '2022-07-01T14:53:02Z', ['x'], 'value']
    type = 'row(j json, d decimal(10, 2), created_at timestamp with time zone, tags array(varchar(1)), onemore varchar)'
    types = []
    scalar_parser = lambda do |value, dtype|
      types << dtype
      value
    end
    column_value(data, type, scalar_parser)
    expect(types).to eq(['json', 'decimal(10, 2)', 'timestamp_with_time_zone', 'varchar(1)', 'varchar'])
  end
end
