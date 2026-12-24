# frozen_string_literal: true

require 'spec_helper'

describe MultiTenant, 'Association methods' do
  let(:account1) { Account.create! name: 'test1' }
  let(:account2) { Account.create! name: 'test2' }
  let(:project1) { Project.create! name: 'something1', account: account1 }
  let(:project2) { Project.create! name: 'something2', account: account2, id: project1.id }

  let(:task1) { Task.create! name: 'task1', project: project1, account: account1 }
  let(:task2) { Task.create! name: 'task2', project: project2, account: account2, id: task1.id }
  let(:manager1) { Manager.create! name: 'manager1', account: account1, tasks: [task1] }
  let(:project3) { Project.create! name: 'something3', account: account1, managers: [manager1] }

  context 'include the tenant_id in queries and' do
    it 'creates a task with correct account_id' do
      expect(project2.tasks.create(name: 'task3').account_id).to eq(account2.id)
    end
    it 'return correct account_id' do
      expect(task1.project.account_id).to_not eq(task2.project.account_id) # belongs_to
      expect(project2.tasks.count).to eq(1)
      expect(project2.tasks.first.account_id).to eq(account2.id) # has_many
    end

    it 'check has_many_belongs_to' do
      MultiTenant.with(account1) do
        expect(manager1.tasks.first.account_id).to eq(task1.account_id) # has_many
      end
    end

    it 'check has_many_belongs_to without tenant in the intermediate table' do
      MultiTenant.with(account1) do
        expect(manager1.tasks.first.account_id).to eq(task1.account_id) # has_many
      end
    end

    it 'check has_many_belongs_to tenant_enabled false' do
      MultiTenant.with(account1) do
        expect(project3.managers.first.id).to eq(manager1.id) # has_many
      end
    end
  end

  context 'when the tenant is not set and' do
    before do
      task1
      task2 # has the same project_id as task1, but belongs to another tenant
    end

    let(:tasks) { Project.find_by!(id: project1.id, account_id: account1.id).tasks }

    def tenant_ids_during_queries(&block)
      tenant_ids = []
      subscriber = ->(*) { tenant_ids << MultiTenant.current_tenant_id }
      ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record', &block)
      tenant_ids.uniq
    end

    it 'compares a collection within the tenant of the owner' do
      expect(tasks).not_to be_loaded
      expect(tenant_ids_during_queries { expect(tasks == [task1]).to be(true) }).to eq([account1.id])
      expect(MultiTenant.current_tenant_id).to be_nil
    end

    it 'compares a collection with an array or another collection' do
      other_tasks = Project.find_by!(id: project2.id, account_id: account2.id).tasks
      project_without_tasks = Project.create!(name: 'something4', account: account1)

      expect(tasks == []).to be(false)
      expect(tasks == Project.find_by!(id: project1.id, account_id: account1.id).tasks).to be(true)
      expect(tasks == project_without_tasks.tasks).to be(false)
      expect(other_tasks == [task2]).to be(true)
    end

    it 'appends a record within the tenant of the owner' do
      task = Task.new(name: 'task3', account: account1)
      expect(tasks).not_to be_loaded

      expect(tenant_ids_during_queries { expect(tasks << task).to equal(tasks) }).to eq([account1.id])
      expect(MultiTenant.current_tenant_id).to be_nil
      expect(task).to be_persisted
      expect(tasks.reload).to contain_exactly(task1, task)
    end

    it 'appends multiple records and arrays' do
      new_tasks = Array.new(4) { |i| Task.new(name: "new task#{i}", account: account1) }

      expect(tasks.public_send(:<<, new_tasks[0], new_tasks[1])).to equal(tasks)
      expect(tasks << new_tasks[2..]).to equal(tasks)
      expect(tasks.reload).to contain_exactly(task1, *new_tasks)
    end
  end
end
