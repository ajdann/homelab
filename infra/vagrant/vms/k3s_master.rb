def configure_k3s_ansible_controller(ansible)
  controller = "/opt/homelab-ansible/venv/bin"
  ansible.install = false
  ansible.compatibility_mode = "2.0"
  ansible.playbook_command = "#{controller}/ansible-playbook"
  ansible.galaxy_command = "#{controller}/ansible-galaxy install --role-file=%{role_file} --roles-path=%{roles_path} --force"
end

def configure_k3s_master(config)
  return unless VM_RESOURCES["k3s-master"][:enabled]

  VM_RESOURCES["k3s-master"][:ips].each_with_index do |ip, i|
    config.vm.define "k3s-master-#{i+1}" do |master|
      km = VM_RESOURCES["k3s-master"]
      forward_api = km.fetch(:forward_api_port, false)
      api_host_port = km.fetch(:api_host_port, 16443)
      kube_host = km[:kubeconfig_api_host].to_s.strip
      kube_host = km[:ips][0] if kube_host.empty?
      kube_port = forward_api ? api_host_port : 6443
      kube_server = forward_api ? "127.0.0.1" : kube_host

      tls_sans = [km[:ips][0], "localhost", "127.0.0.1"]
      tls_sans << kube_host unless tls_sans.include?(kube_host)

      master.vm.box = "ubuntu/jammy64"
      master.vm.hostname = "k3s-master-#{i+1}"
      master.vm.boot_timeout = km.fetch(:boot_timeout, 600)

      # Replace Vagrant's default 22→2222. Port 2222 is commonly taken; auto_correct (e.g. →2200) often leaves `vagrant ssh`/provision stuck.
      ssh_host_port = km.fetch(:ssh_host_port, 22_022) + i
      master.vm.network "forwarded_port", id: "ssh", guest: 22, host: ssh_host_port, host_ip: "127.0.0.1", auto_correct: false

      unless km.fetch(:skip_disk_resize, false)
        master.disksize.size = "60GB"
      end

      if forward_api && i == 0
        master.vm.network "forwarded_port", id: "k3s_api", guest: 6443, host: api_host_port, host_ip: "127.0.0.1", auto_correct: false
      end
      
      # Use private network (internal VirtualBox network)
      master.vm.network "private_network",
        ip: ip,
        virtualbox__intnet: NETWORK_CONFIG[:virtualbox_intnet]

      # Public network configuration (commented out)
      # master.vm.network "public_network", 
      #   ip: ip,  # Uses the IP from vm_resources.rb but you need to change it to your network range
      #   bridge: "auto"  # Automatically select the network adapter
      

      master.vm.provider "virtualbox" do |vb|
        vb.name   = "k3s-master-#{i+1}"
        vb.cpus   = VM_RESOURCES["k3s-master"][:cpus]
        vb.memory = VM_RESOURCES["k3s-master"][:memory]
        # Set VAGRANT_BOOT_GUI=1 when debugging stuck boots (VirtualBox console window).
        vb.gui = true if ENV["VAGRANT_BOOT_GUI"] == "1"
      end

      # configure_netplan(master, ip)
      master.vm.provision "ansible-dependencies", type: "shell", inline: <<-SHELL
        set -eu
        if ! command -v curl >/dev/null; then
          apt-get update
          apt-get install -y curl ca-certificates
        fi
        bash /vagrant/infra/ansible/install-controller.sh /opt/homelab-ansible
      SHELL

      master.vm.provision "ansible_local" do |ansible|
        ansible.playbook = "/vagrant/infra/ansible/playbooks/k8s-server.yaml"
        configure_k3s_ansible_controller(ansible)
        ansible.groups = {
          "k3s_masters" => ["k3s-master-#{i+1}"]
        }
        ansible.extra_vars = {
          vagrant_run: true,
          kubernetes_vip: VM_RESOURCES["k3s-master"][:ips][0],
          kubernetes_tls_sans: tls_sans.join(","),
          kubeconfig_server: kube_server,
          kubeconfig_port: kube_port
        }
      end

      master.vm.provision "ansible_local" do |ansible|
        ansible.playbook = "/vagrant/infra/ansible/playbooks/k8s-bootstrap.yaml"
        ansible.verbose = false
        configure_k3s_ansible_controller(ansible)
        ansible.galaxy_role_file = "/vagrant/infra/ansible/requirements.yaml"
        ansible.groups = {
          "k3s_masters" => ["k3s-master-#{i+1}"]
        }
        ansible.extra_vars = {
          vagrant_run: true,
          kubernetes_vip: VM_RESOURCES["k3s-master"][:ips][0],
          kubernetes_tls_sans: tls_sans.join(","),
          kubeconfig_server: kube_server,
          kubeconfig_port: kube_port
        }
      end

      # Wazuh agent on the VM (toggle in vm_resources :wazuh_agent_provision)
      if km.fetch(:wazuh_agent_provision, false)
        master.vm.provision "ansible_local" do |ansible|
          ansible.playbook = "/vagrant/infra/ansible/playbooks/wazuh-agent.yaml"
          ansible.verbose = false
          configure_k3s_ansible_controller(ansible)
          ansible.groups = {
            "k3s_masters" => ["k3s-master-#{i+1}"]
          }
          ansible.extra_vars = {
            wazuh_manager_ip: VM_RESOURCES["k3s-master"][:ips][0],
            wazuh_manager_port: 31514,
            wazuh_manager_auth_port: 31515,
            wazuh_agent_name: "k3s-master-#{i+1}"
          }
        end
      end
    end
  end
end