def configure_suricata_ips(config)
  settings = VM_RESOURCES["suricata-ips"]
  return unless settings[:enabled]

  config.vm.define "suricata-ips" do |node|
    node.vm.box = "bento/ubuntu-24.04"
    node.vm.hostname = "suricata-ips"
    node.vm.synced_folder "..", "/vagrant", disabled: true
    node.vm.network "forwarded_port", id: "ssh", guest: 22, host: settings[:ssh_host_port],
                    host_ip: "127.0.0.1", auto_correct: false
    node.vm.network "private_network", ip: settings[:client_ip], netmask: "255.255.255.0",
                    virtualbox__intnet: "ips-client"
    node.vm.network "private_network", ip: settings[:server_ip], netmask: "255.255.255.0",
                    virtualbox__intnet: "ips-server"

    node.vm.provider "virtualbox" do |provider|
      provider.name = "suricata-ips"
      provider.cpus = settings[:cpus]
      provider.memory = settings[:memory]
    end

    node.vm.provision "shell", path: File.expand_path("../suricata-ips/install.sh", __dir__),
                      args: [settings[:client_ip], settings[:server_ip]]
  end
end
