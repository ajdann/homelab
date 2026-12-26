def configure_wazuh(config)
  settings = VM_RESOURCES["wazuh"]
  return unless settings[:enabled]

  config.vm.define "wazuh" do |node|
    node.vm.box = "bento/ubuntu-24.04"
    node.vm.hostname = "wazuh"
    node.vm.boot_timeout = 900
    node.vm.synced_folder "..", "/vagrant", disabled: true
    node.vm.network "forwarded_port", id: "ssh", guest: 22, host: settings[:ssh_host_port], host_ip: "127.0.0.1", auto_correct: false
    node.vm.network "forwarded_port", guest: 443, host: settings[:dashboard_host_port], host_ip: "127.0.0.1", auto_correct: false
    node.vm.network "private_network", ip: settings[:ip], virtualbox__intnet: NETWORK_CONFIG[:virtualbox_intnet]
    node.disksize.size = "120GB"
    node.vm.provider "virtualbox" do |provider|
      provider.name = "wazuh"
      provider.cpus = settings[:cpus]
      provider.memory = settings[:memory]
    end
    node.vm.provision "file", source: File.expand_path("vagrant/wazuh/install.sh", __dir__ + "/../.."), destination: "/tmp/homelab-wazuh-install.sh"
    node.vm.provision "shell", inline: "bash /tmp/homelab-wazuh-install.sh #{settings[:ip]} #{VM_RESOURCES['k3s-master'][:ips][0]}"
  end
end
